import Foundation

// BiologicalAgeEngine.swift — one biological age, from what the strap measures over the last 90 days.
//
// The number is an EFFECTIVE AGE (Spiegelhalter 2016): the age at which the average adult carries the
// all-cause mortality hazard that published cohorts associate with these measurements. Adult mortality
// rises about 10 % per year of age, so a log-hazard difference divides by ln(1.1) to become years.
//
// Each factor is a curve read from a cohort or meta-analysis, centred on the average adult. Factors that
// carry the same information (a low sleeping heart rate, a high HRV and a lot of exercise travel together)
// are not simply added: each curve is weighted by the part of its effect the other known factors do not
// already explain. A factor that is not measured is left out and widens the margin; it is never a penalty.
//
// Sources, constants, exclusions and limits: docs/BIOLOGICAL_AGE.md. The centring constants come from
// Tools/bio_age_calibration.py. This replaces Fitness Age and Body Age on Apple platforms; the two older
// engines stay for VO₂max, the Rest score and the Android app.
//
// A population estimate. Not a medical age, not a prediction, and blind to everything a strap cannot see
// (smoking, blood pressure, blood lipids, body composition).

public enum BiologicalAgeEngine {

    // MARK: - Model

    public enum Factor: String, CaseIterable, Sendable {
        case sleepingHeartRate, hrv, steps, exercise, strength, sleepDuration, sleepRegularity
    }

    /// Averages over the window. nil means unknown, which is different from zero.
    public struct Inputs: Equatable, Sendable {
        /// Calendar age in years, fractional.
        public var age: Double
        /// "male", "female", anything else uses the midpoint of the two references.
        public var sex: String
        /// Mean heart rate while asleep (bpm).
        public var sleepingHeartRate: Double?
        /// Overnight RMSSD (ms).
        public var hrv: Double?
        /// Steps per day.
        public var steps: Double?
        /// Aerobic exercise from recorded workouts, MET-hours per week.
        public var exercise: Double?
        /// Recorded strength training, minutes per week.
        public var strength: Double?
        /// Hours asleep per night.
        public var sleepDuration: Double?
        /// Sleep Regularity Index, -100 to 100.
        public var sleepRegularity: Double?

        public init(age: Double, sex: String, sleepingHeartRate: Double? = nil, hrv: Double? = nil,
                    steps: Double? = nil, exercise: Double? = nil, strength: Double? = nil,
                    sleepDuration: Double? = nil, sleepRegularity: Double? = nil) {
            self.age = age; self.sex = sex; self.sleepingHeartRate = sleepingHeartRate; self.hrv = hrv
            self.steps = steps; self.exercise = exercise; self.strength = strength
            self.sleepDuration = sleepDuration; self.sleepRegularity = sleepRegularity
        }

        public func value(_ factor: Factor) -> Double? {
            switch factor {
            case .sleepingHeartRate: return sleepingHeartRate
            case .hrv:               return hrv
            case .steps:             return steps
            case .exercise:          return exercise
            case .strength:          return strength
            case .sleepDuration:     return sleepDuration
            case .sleepRegularity:   return sleepRegularity
            }
        }
    }

    public struct Contribution: Equatable, Sendable {
        public let factor: Factor
        /// The averaged measurement the years come from.
        public let value: Double
        /// Years added (positive) or removed (negative), next to an average adult of the same age and sex.
        public let years: Double
    }

    public struct Result: Equatable, Sendable {
        public let chronologicalAge: Double
        /// Known factors, in `Factor` order. Their years sum exactly to `delta`.
        public let contributions: [Contribution]
        /// Factors with no usable measurement in the window.
        public let missing: [Factor]
        /// Half-width of the 80 % interval, in years.
        public let margin: Double

        /// Biological minus calendar age. Negative is younger.
        public var delta: Double { contributions.reduce(0) { $0 + $1.years } }
        public var biologicalAge: Double { chronologicalAge + delta }
        /// The same gap on a 0-100 scale, 50 being the average adult, so the Vitality score can never
        /// tell a different story from the age.
        public var vitality: Double { min(100, max(0, 50 - 2.5 * delta)) }
    }

    /// Log-hazard per year of adult ageing.
    static let hazardPerYear = log(1.1)
    public static let ageRange: ClosedRange<Double> = 18...100
    /// Below this the average of what is known says too little to call it an age.
    public static let minFactors = 3

    /// nil without a plausible adult age, a sleeping heart rate, and `minFactors` known factors.
    public static func compute(_ inputs: Inputs) -> Result? {
        guard ageRange.contains(inputs.age), inputs.sleepingHeartRate != nil else { return nil }
        var hazards: [(factor: Factor, value: Double, centred: Double)] = []
        var missing: [Factor] = []
        for factor in Factor.allCases {
            guard let value = inputs.value(factor), value.isFinite else { missing.append(factor); continue }
            let centred = logHazard(factor, value, age: inputs.age, sex: inputs.sex) - reference(factor).mean
            // Recorded workouts are a floor on what somebody does. Without steps to say how active the
            // days really are, a short workout list is missing information, not evidence of inactivity.
            if factor == .exercise, inputs.steps == nil, centred > 0 { missing.append(factor); continue }
            hazards.append((factor, value, centred))
        }
        guard hazards.count >= minFactors else { return nil }

        let weights = jointWeights(hazards.map(\.factor))
        let allWeights = jointWeights(Factor.allCases)
        var contributions: [Contribution] = []
        var variance = 0.0
        for (hazard, weight) in zip(hazards, weights) {
            contributions.append(Contribution(factor: hazard.factor, value: hazard.value,
                                              years: weight * hazard.centred / hazardPerYear))
            let error = uncertainty(hazard.factor)
            variance += pow(weight, 2) * (pow(error.relative * hazard.centred, 2) + pow(error.fixed, 2))
        }
        for factor in missing {
            let index = Factor.allCases.firstIndex(of: factor)!
            variance += pow(allWeights[index] * reference(factor).sd, 2)
        }
        return Result(chronologicalAge: inputs.age, contributions: contributions, missing: missing,
                      margin: 1.28 * variance.squareRoot() / hazardPerYear)
    }

    // MARK: - Curves

    /// ln(hazard ratio) of a measurement, before centring. Flat outside the range each study covers:
    /// the model never extrapolates past the published data.
    static func logHazard(_ factor: Factor, _ value: Double, age: Double, sex: String) -> Double {
        switch factor {
        case .sleepingHeartRate:
            return log(1.17) / 10 * (min(95, max(45, value)) - sleepingHeartRateReference(sex: sex))
        case .hrv:
            guard value > 0 else { return 0 }
            let gap = log(value) - log(hrvReference(age: age, sex: sex))
            return -log(1.19) * min(1.2, max(-1.2, gap))
        case .steps:           return interpolate(value, stepsCurve)
        case .exercise:        return interpolate(value, exerciseCurve)
        case .strength:        return interpolate(value, strengthCurve)
        case .sleepDuration:   return interpolate(value, sleepDurationCurve)
        case .sleepRegularity: return interpolate(value, sleepRegularityCurve)
        }
    }

    /// Steps per day, device-measured (Paluch 2022, 15 cohorts).
    private static let stepsCurve: [(Double, Double)] =
        [(3553, 0), (5801, log(0.60)), (7842, log(0.55)), (10901, log(0.47))]
    /// Leisure-time MET-hours per week, category midpoints (Arem 2015, 661 137 adults).
    private static let exerciseCurve: [(Double, Double)] =
        [(0, 0), (3.75, log(0.80)), (11.25, log(0.69)), (18.75, log(0.63)), (31.25, log(0.61))]
    /// Strength minutes per week, independent of aerobic activity (Momma 2022, 16 cohorts).
    private static let strengthCurve: [(Double, Double)] = [(0, 0), (40, log(0.85))]
    /// Hours asleep, estimated jointly with regularity by accelerometer (Windred 2024, model 3). The two
    /// middle quintiles are averaged to stay monotonic. Past 8.5 h the penalty is Yin 2017's.
    private static let sleepDurationCurve: [(Double, Double)] =
        [(5.54, 0), (6.34, log(0.89)), (6.82, log(0.89)), (7.28, log(0.84)), (8.5, log(0.84)),
         (10, log(0.84) + 1.5 * log(1.13))]
    /// Sleep Regularity Index, quintile medians from the same model (Windred 2024).
    private static let sleepRegularityCurve: [(Double, Double)] =
        [(65.1, 0), (75.6, log(0.83)), (81.0, log(0.78)), (85.2, log(0.75)), (89.8, log(0.74))]

    /// Midpoint of the 95 % range of resting heart rate by sex (Quer 2020, 92 457 wearable users).
    static func sleepingHeartRateReference(sex: String) -> Double {
        switch sex.lowercased() {
        case "male":   return 65
        case "female": return 67.5
        default:       return 66.25
        }
    }

    /// Median RMSSD at an age: the Lifelines medians (Tegegne 2020, 84 772 adults), raised by 25 % because
    /// they come from a waking 10-second ECG while the strap averages the night.
    static func hrvReference(age: Double, sex: String) -> Double {
        let men = interpolate(age, hrvMen), women = interpolate(age, hrvWomen)
        let waking: Double
        switch sex.lowercased() {
        case "male":   waking = men
        case "female": waking = women
        default:       waking = (men + women) / 2
        }
        return 1.25 * waking
    }
    private static let hrvMen: [(Double, Double)] =
        [(22, 47.6), (27, 42.3), (32, 36.9), (37, 32.8), (42, 29.0), (47, 26.0),
         (52, 23.7), (57, 21.0), (62, 19.1), (67, 17.7), (72, 16.0)]
    private static let hrvWomen: [(Double, Double)] =
        [(22, 52.1), (27, 47.5), (32, 42.3), (37, 37.9), (42, 33.9), (47, 29.2),
         (52, 26.6), (57, 22.5), (62, 20.5), (67, 17.8), (72, 18.3)]

    static func interpolate(_ x: Double, _ points: [(Double, Double)]) -> Double {
        guard let first = points.first, let last = points.last else { return 0 }
        if x <= first.0 { return first.1 }
        for (a, b) in zip(points, points.dropFirst()) where x <= b.0 {
            return a.1 + (b.1 - a.1) * (x - a.0) / (b.0 - a.0)
        }
        return last.1
    }

    // MARK: - Population constants

    /// Mean and spread of each curve over the general adult population (Tools/bio_age_calibration.py).
    static func reference(_ factor: Factor) -> (mean: Double, sd: Double) {
        switch factor {
        case .sleepingHeartRate: return (0, 0.1209)
        case .hrv:               return (0, 0.0826)
        case .steps:             return (-0.5620, 0.1877)
        case .exercise:          return (-0.3331, 0.1579)
        case .strength:          return (-0.0448, 0.0704)
        case .sleepDuration:     return (-0.1127, 0.0589)
        case .sleepRegularity:   return (-0.2062, 0.1022)
        }
    }

    /// Standard error of each factor: the published confidence interval of its effect (relative), plus how
    /// far the reference or the measurement itself may be off (fixed, in log-hazard).
    private static func uncertainty(_ factor: Factor) -> (relative: Double, fixed: Double) {
        switch factor {
        case .sleepingHeartRate: return (0.14, 0.031)
        case .hrv:               return (0.22, 0.021)
        case .steps:             return (0.11, 0.040)
        case .exercise:          return (0.10, 0.050)
        case .strength:          return (0.26, 0.020)
        case .sleepDuration:     return (0.50, 0.020)
        case .sleepRegularity:   return (0.31, 0.020)
        }
    }

    /// How much two factors repeat each other, where the source studies did not already adjust for it.
    /// Zero for strength (pooled independent of aerobic activity) and within sleep (one joint model).
    static func overlap(_ a: Factor, _ b: Factor) -> Double {
        if a == b { return 1 }
        switch Set([a, b]) {
        case [.sleepingHeartRate, .hrv]:             return 0.50
        case [.sleepingHeartRate, .steps]:           return 0.25
        case [.sleepingHeartRate, .exercise]:        return 0.30
        case [.sleepingHeartRate, .sleepRegularity]: return 0.10
        case [.hrv, .steps]:                         return 0.15
        case [.hrv, .exercise]:                      return 0.20
        case [.hrv, .sleepRegularity]:               return 0.10
        case [.steps, .exercise]:                    return 0.50
        default:                                     return 0
        }
    }

    /// The share of each factor's own effect that the other factors in the list do not explain. With u the
    /// standardised marginal effects and R their overlap, the joint coefficients are R⁻¹s, so each curve is
    /// scaled by (R⁻¹s)/s. Kept within 0...1: overlap may shrink an effect, never amplify or reverse it.
    static func jointWeights(_ factors: [Factor]) -> [Double] {
        let sds = factors.map { reference($0).sd }
        var rows = factors.indices.map { i in factors.map { overlap(factors[i], $0) } + [sds[i]] }
        let n = factors.count
        for column in 0..<n {
            // R is symmetric positive definite, so the diagonal pivot is never zero.
            for row in 0..<n where row != column {
                let k = rows[row][column] / rows[column][column]
                for j in column...n { rows[row][j] -= k * rows[column][j] }
            }
        }
        return (0..<n).map { min(1, max(0, rows[$0][n] / rows[$0][$0] / sds[$0])) }
    }
}
