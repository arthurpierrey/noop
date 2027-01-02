import XCTest
@testable import StrandAnalytics

final class BiologicalAgeHistoryTests: XCTestCase {

    private let midnight = 1_700_000_000 / 86_400 * 86_400
    private func key(_ i: Int) -> String { String(format: "d%03d", i) }

    private func history(nights: Int, steps: Double? = 8000) -> BiologicalAgeHistory {
        .init(days: (0..<nights).map { .init(day: key($0), sleepingHeartRate: 58, hrv: $0 % 2 == 0 ? 20 : 80,
                                            sleepHours: 7.2, steps: steps) },
              sleeps: (0..<nights).map { let s = midnight + $0 * 86_400 - 3600; return s..<(s + 8 * 3600) },
              workouts: [])
    }
    private func inputs(_ h: BiologicalAgeHistory, days: Int = 90) -> BiologicalAgeEngine.Inputs? {
        h.inputs(firstDay: key(0), lastDay: key(days - 1), startTs: midnight, endTs: midnight + days * 86_400,
                 age: 40, sex: "male")
    }

    func testAveragesTheWindow() {
        let i = inputs(history(nights: 90))!
        XCTAssertEqual(i.sleepingHeartRate!, 58, accuracy: 1e-9)
        XCTAssertEqual(i.hrv!, 40, accuracy: 1e-9)          // geometric mean of 20 and 80
        XCTAssertEqual(i.steps!, 8000, accuracy: 1e-9)
        XCTAssertEqual(i.sleepDuration!, 7.2, accuracy: 1e-9)
        XCTAssertEqual(i.sleepRegularity!, 100, accuracy: 1e-9)
        XCTAssertNil(i.exercise)
        XCTAssertNil(i.strength)
    }

    func testNeedsTwoWeeksOfNights() {
        XCTAssertNil(inputs(history(nights: 13)))
        XCTAssertNotNil(inputs(history(nights: 14)))
    }

    func testIgnoresImplausibleAndMissingReadings() {
        var h = history(nights: 40)
        h.days[3].sleepingHeartRate = 0
        h.days[4].steps = 12
        h.days[5].hrv = nil
        XCTAssertEqual(inputs(h)!.sleepingHeartRate!, 58, accuracy: 1e-9)
        XCTAssertEqual(inputs(h)!.steps!, 8000, accuracy: 1e-9)
        XCTAssertEqual(h.nights(from: key(0), to: key(89)), 39)
    }

    func testWorkoutsSplitIntoAerobicAndStrength() {
        var h = history(nights: 90)
        // Every week: one hour of running, 30 minutes of lifting, and a sauna.
        h.workouts = (0..<12).flatMap { w -> [BiologicalAgeHistory.Workout] in
            let t = midnight + w * 604_800 + 50_000
            return [.init(start: t, seconds: 3600, sport: "Running"),
                    .init(start: t + 90_000, seconds: 1800, sport: "Strength Trainer"),
                    .init(start: t + 180_000, seconds: 1200, sport: "Sauna")]
        }
        let i = inputs(h)!
        XCTAssertEqual(i.exercise!, 9.8 * 12 / (90.0 / 7), accuracy: 1e-9)
        XCTAssertEqual(i.strength!, 30 * 12 / (90.0 / 7), accuracy: 1e-9)
    }

    func testAnOccasionalWorkoutIsNotAHabitOfRecording() {
        var h = history(nights: 90)
        h.workouts = [.init(start: midnight + 1000, seconds: 3600, sport: "Running"),
                      .init(start: midnight + 604_800, seconds: 3600, sport: "Running")]
        XCTAssertNil(inputs(h)!.exercise)
        XCTAssertNil(inputs(h)!.strength)
    }

    // MARK: - Regularity

    func testRegularityTracksHowMuchBedtimeMoves() {
        func sri(_ shift: (Int) -> Int) -> Double {
            let sleeps = (0..<30).map { d -> Range<Int> in
                let s = midnight + d * 86_400 + 82_800 + shift(d); return s..<(s + 8 * 3600)
            }
            return SleepRegularityIndex.compute(sleeps: sleeps, from: midnight + 43_200, to: midnight + 43_200 + 29 * 86_400)!
        }
        XCTAssertEqual(sri { _ in 0 }, 100, accuracy: 1e-9)
        // Alternating by one hour mismatches one hour at each end: 2 h of 24, so 100 - 200·2/24.
        XCTAssertEqual(sri { $0 % 2 * 3600 }, 100 - 200 * 2 / 24, accuracy: 1e-9)
        XCTAssertEqual(sri { $0 % 2 * 3 * 3600 }, 100 - 200 * 6 / 24, accuracy: 1e-9)
    }

    func testNightsWithoutTheStrapAreSkippedNotReadAsAwake() {
        let start = midnight + 43_200
        let all = (0..<40).map { d -> Range<Int> in let s = start + d * 86_400 + 39_600; return s..<(s + 8 * 3600) }
        let gaps = all.enumerated().filter { ![5, 6, 20].contains($0.offset) }.map(\.element)
        XCTAssertEqual(SleepRegularityIndex.compute(sleeps: gaps, from: start, to: start + 40 * 86_400)!, 100, accuracy: 1e-9)
        XCTAssertNil(SleepRegularityIndex.compute(sleeps: Array(all.prefix(10)), from: start, to: start + 40 * 86_400))
        XCTAssertNil(SleepRegularityIndex.compute(sleeps: [], from: start, to: start))
    }

    // MARK: - Sports

    func testSportsLandWhereTheyShould() {
        func kind(_ s: String, _ hr: Double? = nil) -> WorkoutLoad.Kind { WorkoutLoad.kind(sport: s, averageHeartRate: hr, age: 40) }
        for s in ["Strength", "Strength Trainer", "Weightlifting", "Functional Fitness", "Bodybuilding"] {
            XCTAssertEqual(kind(s), .strength, s)
        }
        for s in ["Sauna", "Meditation", "Ice Bath"] { XCTAssertEqual(kind(s), .notExercise, s) }
        XCTAssertEqual(kind("Treadmill walk"), .aerobic(met: 3.5))
        XCTAssertEqual(kind("Table tennis"), .aerobic(met: 4))
        XCTAssertEqual(kind("Tennis"), .aerobic(met: 7.2))
        XCTAssertEqual(kind("Spin"), .aerobic(met: 8.5))
        // Unknown name: placed by heart rate against 208 - 0.7·40 = 180.
        XCTAssertEqual(kind("Activity", 100), .aerobic(met: 3))
        XCTAssertEqual(kind("Activity", 125), .aerobic(met: 4.5))
        XCTAssertEqual(kind("Activity", 150), .aerobic(met: 7.5))
        XCTAssertEqual(kind("Activity"), .aerobic(met: 4))
    }
}
