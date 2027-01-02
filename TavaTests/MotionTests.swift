import SwiftUI
import Testing

@testable import Tava

// MARK: The motion language

struct MotionTests {
    @MainActor @Test func resumeIsFeltOnceEvenWhenStartingIsVisible() {
        #expect(GuidedView.isPauseOrResume(from: .playing, to: .paused))
        #expect(GuidedView.isPauseOrResume(from: .paused, to: .playing))
        #expect(GuidedView.isPauseOrResume(from: .paused, to: .starting))
        #expect(!GuidedView.isPauseOrResume(from: .starting, to: .playing))
        #expect(!GuidedView.isPauseOrResume(from: .starting, to: .paused))
        #expect(!GuidedView.isPauseOrResume(from: .paused, to: .finished))
    }

    @Test func everyMotionIsShortEnoughToStayOutOfTheWay() {
        for motion in Motion.allCases {
            #expect(motion.duration > 0, "\(motion)")
            // Only a line drawn once, on a page shown once, may take more than 0.4 s.
            #expect(motion.duration <= (motion == .draw ? 0.6 : 0.4), "\(motion)")
        }
        // Feedback for a touch and the controls under a finger come first.
        #expect(Motion.press.duration <= 0.16)
        #expect(Motion.quick.duration < Motion.swap.duration)
        #expect(Motion.swap.duration < Motion.page.duration)
    }

    @Test func reduceMotionDropsMovementAndKeepsFades() {
        for motion in Motion.allCases {
            #expect(motion.animation(reduced: false) == motion.animation, "\(motion)")
        }
        // A change of opacity or colour still says what happened.
        for motion in [Motion.press, .quick, .swap] {
            #expect(!motion.movesThings)
            #expect(motion.animation(reduced: true) == motion.animation, "\(motion)")
        }
        // What moves or resizes things happens at once.
        for motion in [Motion.step, .unfold, .settle, .draw] {
            #expect(motion.movesThings)
            #expect(motion.animation(reduced: true) == nil, "\(motion)")
        }
        // A change of exercise is still shown, as a cross-fade.
        #expect(Motion.page.movesThings)
        #expect(Motion.page.animation(reduced: true) == Motion.swap.animation)
    }
}

// MARK: Lines that settle

struct ReadingsTests {
    @Test func readingsMoveTogetherFromOneRowToTheNext() {
        let from = Readings(values: [0, 0.5, 1])
        let to = Readings(values: [1, 0.5, 0])
        var halfway = to - from
        halfway.scale(by: 0.5)
        #expect((from + halfway).values == [0.5, 0.5, 0.5])
        #expect((to - from).magnitudeSquared == 2)
        #expect(Readings.zero.values.isEmpty)
    }

    @Test func aShorterRowCountsItsMissingValuesAsZero() {
        // A day that had no line yet, such as one that was in the future.
        let empty = Readings(values: [])
        let day = Readings(values: [0, 0.4, 0.8])
        #expect((empty + day).values == day.values)
        #expect((day - empty).values == day.values)
        #expect((empty - day).values == [0, -0.4, -0.8])
        #expect((Readings(values: [1]) + day).values == [1, 0.4, 0.8])
    }

    @Test func aPulseLineDrawsWhatItsReadingsSay() {
        var line = PulseLine(values: [0, 1, 0])
        #expect(line.animatableData.values == [0, 1, 0])
        line.animatableData = Readings(values: [0, 0.5, 0])
        #expect(line.values == [0, 0.5, 0])
        // Halfway to a peak is half its height: 1 pt above the bottom, then half of 20.
        let bounds = line.path(in: CGRect(x: 0, y: 0, width: 100, height: 22)).boundingRect
        #expect(abs(bounds.minY - 11) < 0.001)
        #expect(abs(bounds.maxY - 21) < 0.001)
    }
}
