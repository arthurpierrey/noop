import XCTest
@testable import StrandAnalytics

/// Expected years come from an independent Python evaluation of the same published curves
/// (Tools/bio_age_calibration.py), not from this implementation. All people here are invented.
final class BiologicalAgeEngineTests: XCTestCase {

    private typealias Engine = BiologicalAgeEngine

    private func check(_ inputs: Engine.Inputs, years: [Engine.Factor: Double], age: Double, margin: Double,
                       file: StaticString = #filePath, line: UInt = #line) {
        guard let r = Engine.compute(inputs) else { return XCTFail("no result", file: file, line: line) }
        XCTAssertEqual(Set(r.contributions.map(\.factor)), Set(years.keys), file: file, line: line)
        for c in r.contributions {
            XCTAssertEqual(c.years, years[c.factor] ?? .nan, accuracy: 0.002, "\(c.factor)", file: file, line: line)
        }
        XCTAssertEqual(r.biologicalAge, age, accuracy: 0.005, file: file, line: line)
        XCTAssertEqual(r.margin, margin, accuracy: 0.005, file: file, line: line)
    }

    func testMatchesIndependentEvaluation() {
        check(.init(age: 45, sex: "male", sleepingHeartRate: 58, hrv: 42, steps: 9500, exercise: 12,
                    strength: 45, sleepDuration: 7.4, sleepRegularity: 84),
              years: [.sleepingHeartRate: -0.4624, .hrv: -0.0643, .steps: -0.9311, .exercise: -0.2245,
                      .strength: -1.2351, .sleepDuration: -0.6469, .sleepRegularity: -0.6924],
              age: 40.7434, margin: 0.963)
        check(.init(age: 52.5, sex: "female", sleepingHeartRate: 78, hrv: 18, steps: 3200, exercise: 0,
                    strength: 0, sleepDuration: 5.6, sleepRegularity: 62),
              years: [.sleepingHeartRate: 0.6936, .hrv: 0.1819, .steps: 4.3233, .exercise: 1.5891,
                      .strength: 0.47, .sleepDuration: 1.0908, .sleepRegularity: 2.0317],
              age: 62.8803, margin: 1.4415)
        check(.init(age: 70, sex: "male", sleepingHeartRate: 66, sleepDuration: 9.4, sleepRegularity: 88),
              years: [.sleepingHeartRate: 0.1523, .sleepDuration: 0.5072, .sleepRegularity: -0.8377],
              age: 69.8218, margin: 2.4016)
    }

    /// Without steps, a short workout list says nothing about how active somebody is.
    func testFewWorkoutsAreNotInactivityWhenStepsAreUnknown() {
        let sparse = Engine.Inputs(age: 33, sex: "other", sleepingHeartRate: 61, hrv: 55, exercise: 2,
                                   strength: 20, sleepDuration: 6.6, sleepRegularity: 77)
        check(sparse, years: [.sleepingHeartRate: -0.7164, .hrv: -0.0661, .strength: -0.3825,
                              .sleepDuration: -0.0402, .sleepRegularity: 0.0347],
              age: 31.8295, margin: 2.1691)
        XCTAssertEqual(Engine.compute(sparse)?.missing, [.steps, .exercise])

        var active = sparse
        active.exercise = 20
        XCTAssertLessThan(Engine.compute(active)!.contributions.first { $0.factor == .exercise }!.years, 0)
    }

    func testBetterMeasurementsNeverAgeAnyone() {
        let base = Engine.Inputs(age: 50, sex: "male", sleepingHeartRate: 65, hrv: 30, steps: 7000, exercise: 9,
                                 strength: 10, sleepDuration: 6.5, sleepRegularity: 78)
        func sweep(_ key: WritableKeyPath<Engine.Inputs, Double?>, _ values: [Double], _ name: String) {
            var last = Double.infinity
            for v in values {
                var i = base; i[keyPath: key] = v
                let age = Engine.compute(i)!.biologicalAge
                XCTAssertLessThanOrEqual(age, last + 1e-9, "\(name) at \(v)")
                last = age
            }
        }
        sweep(\.sleepingHeartRate, stride(from: 110, through: 35, by: -5).map { $0 }, "heart rate")
        sweep(\.hrv, stride(from: 8, through: 200, by: 8).map { $0 }, "hrv")
        sweep(\.steps, stride(from: 500, through: 25_000, by: 500).map { $0 }, "steps")
        sweep(\.exercise, stride(from: 0, through: 90, by: 3).map { $0 }, "exercise")
        sweep(\.strength, stride(from: 0, through: 300, by: 10).map { $0 }, "strength")
        sweep(\.sleepDuration, stride(from: 4, through: 8.5, by: 0.25).map { $0 }, "sleep up to 8.5 h")
        sweep(\.sleepRegularity, stride(from: 20, through: 100, by: 4).map { $0 }, "regularity")
    }

    func testVeryLongSleepCostsYears() {
        func age(_ hours: Double) -> Double {
            Engine.compute(.init(age: 50, sex: "male", sleepingHeartRate: 65, sleepDuration: hours,
                                 sleepRegularity: 80))!.biologicalAge
        }
        XCTAssertEqual(age(7.5), age(8.5), accuracy: 1e-9)
        XCTAssertGreaterThan(age(9.5), age(8.5))
    }

    /// The older scale stopped at 20, so a fit 27-year-old could only ever read "20 or younger".
    func testYoungAdultsAreNotPinnedToAFloor() {
        func age(_ hr: Double) -> Double {
            Engine.compute(.init(age: 22, sex: "female", sleepingHeartRate: hr, sleepDuration: 7.5,
                                 sleepRegularity: 86))!.biologicalAge
        }
        XCTAssertLessThan(age(58), 21)
        XCTAssertLessThan(age(52), age(58))
    }

    func testOverlapShrinksButNeverReversesOrAmplifies() {
        for w in Engine.jointWeights(Engine.Factor.allCases) { XCTAssertTrue((0...1).contains(w)) }
        XCTAssertEqual(Engine.jointWeights([.strength])[0], 1, accuracy: 1e-12)
        let pair = Engine.jointWeights([.steps, .exercise])
        XCTAssertLessThan(pair[0] * 0.1877 + pair[1] * 0.1579, 0.1877 + 0.1579)
        // R⁻¹s / s by hand for two factors: (s₁ - r·s₂) / (1 - r²) / s₁.
        XCTAssertEqual(pair[0], (0.1877 - 0.5 * 0.1579) / 0.75 / 0.1877, accuracy: 1e-9)
    }

    func testUnknownFactorsWidenTheMarginInsteadOfCostingYears() {
        let full = Engine.Inputs(age: 40, sex: "male", sleepingHeartRate: 65, hrv: 38, steps: 7731, exercise: 10,
                                 strength: 10, sleepDuration: 6.8, sleepRegularity: 80)
        var partial = full; partial.steps = nil; partial.strength = nil
        let a = Engine.compute(full)!, b = Engine.compute(partial)!
        XCTAssertGreaterThan(b.margin, a.margin)
        XCTAssertEqual(a.biologicalAge, b.biologicalAge, accuracy: 1)
        XCTAssertEqual(b.missing, [.steps, .strength])
    }

    func testVitalityIsTheSameGapOnAnotherScale() {
        let r = Engine.compute(.init(age: 45, sex: "male", sleepingHeartRate: 58, sleepDuration: 7.4,
                                     sleepRegularity: 84))!
        XCTAssertEqual(r.vitality, 50 - 2.5 * (r.biologicalAge - 45), accuracy: 1e-9)
        XCTAssertEqual(r.delta, r.contributions.reduce(0) { $0 + $1.years }, accuracy: 1e-12)
    }

    func testRefusesWhatItCannotSupport() {
        XCTAssertNil(Engine.compute(.init(age: 45, sex: "male", steps: 9000, sleepDuration: 7, sleepRegularity: 80)))
        XCTAssertNil(Engine.compute(.init(age: 45, sex: "male", sleepingHeartRate: 60, hrv: 40)))
        XCTAssertNil(Engine.compute(.init(age: 15, sex: "male", sleepingHeartRate: 60, hrv: 40, steps: 9000)))
        XCTAssertNil(Engine.compute(.init(age: 45, sex: "male", sleepingHeartRate: 60, hrv: .nan, steps: 9000)))
    }
}
