import Foundation

// BiologicalAgeHistory.swift — turns stored days, nights and workouts into the 90-day averages
// BiologicalAgeEngine reads. Pure: the app supplies the rows and the calendar bounds.

public struct BiologicalAgeHistory: Sendable {

    public struct Day: Equatable, Sendable {
        /// Local "yyyy-MM-dd".
        public var day: String
        public var sleepingHeartRate: Double?
        public var hrv: Double?
        public var sleepHours: Double?
        public var steps: Double?

        public init(day: String, sleepingHeartRate: Double? = nil, hrv: Double? = nil,
                    sleepHours: Double? = nil, steps: Double? = nil) {
            self.day = day; self.sleepingHeartRate = sleepingHeartRate; self.hrv = hrv
            self.sleepHours = sleepHours; self.steps = steps
        }
    }

    public struct Workout: Equatable, Sendable {
        public var start: Int
        public var seconds: Double
        public var sport: String
        public var averageHeartRate: Double?

        public init(start: Int, seconds: Double, sport: String, averageHeartRate: Double? = nil) {
            self.start = start; self.seconds = seconds; self.sport = sport
            self.averageHeartRate = averageHeartRate
        }
    }

    public var days: [Day]
    /// Sleep blocks as unix seconds, naps included.
    public var sleeps: [Range<Int>]
    public var workouts: [Workout]

    public init(days: [Day], sleeps: [Range<Int>], workouts: [Workout]) {
        self.days = days; self.sleeps = sleeps; self.workouts = workouts
    }

    /// Long enough to read habits rather than a good or a bad week.
    public static let averagedDays = 90
    /// Nights with a sleeping heart rate needed before an age is shown.
    public static let minNights = 14
    public static let minStepDays = 14
    /// Workouts on at least this many separate weeks: below that the list is not a habit of recording.
    public static let minWorkoutWeeks = 3

    public func nights(from firstDay: String, to lastDay: String) -> Int {
        window(firstDay, lastDay).filter { Self.plausible($0.sleepingHeartRate, 30...120) != nil }.count
    }

    private func window(_ firstDay: String, _ lastDay: String) -> [Day] {
        days.filter { $0.day >= firstDay && $0.day <= lastDay }
    }

    /// The window's averages, or nil with too few nights. `startTs`/`endTs` are local midnight at the start
    /// of `firstDay` and at the end of `lastDay`.
    public func inputs(firstDay: String, lastDay: String, startTs: Int, endTs: Int,
                       age: Double, sex: String) -> BiologicalAgeEngine.Inputs? {
        let window = window(firstDay, lastDay)
        func values(_ get: (Day) -> Double?, _ range: ClosedRange<Double>, atLeast: Int) -> [Double]? {
            let kept = window.compactMap { Self.plausible(get($0), range) }
            return kept.count >= atLeast ? kept : nil
        }
        func mean(_ v: [Double]) -> Double { v.reduce(0, +) / Double(v.count) }

        guard let heart = values(\.sleepingHeartRate, 30...120, atLeast: Self.minNights) else { return nil }
        var inputs = BiologicalAgeEngine.Inputs(age: age, sex: sex, sleepingHeartRate: mean(heart))
        // RMSSD is log-normal: average its logarithm, as the cohorts do.
        inputs.hrv = values(\.hrv, 5...250, atLeast: Self.minNights).map { exp(mean($0.map { log($0) })) }
        inputs.sleepDuration = values(\.sleepHours, 1...16, atLeast: Self.minNights).map(mean)
        // A day under 200 steps is a strap left on a table.
        inputs.steps = values(\.steps, 200...100_000, atLeast: Self.minStepDays).map(mean)
        // Noon to noon keeps each night in one piece.
        inputs.sleepRegularity = SleepRegularityIndex.compute(
            sleeps: sleeps, from: startTs + 43_200, to: endTs - 43_200)

        let sessions = workouts.filter { $0.start >= startTs && $0.start < endTs && $0.seconds > 0 }
        if Set(sessions.map { ($0.start - startTs) / 604_800 }).count >= Self.minWorkoutWeeks {
            let weeks = Double(endTs - startTs) / 604_800
            var metHours = 0.0, strengthMinutes = 0.0
            for session in sessions {
                // One forgotten recording must not count as a day-long session.
                let seconds = min(session.seconds, 6 * 3600)
                switch WorkoutLoad.kind(sport: session.sport, averageHeartRate: session.averageHeartRate, age: age) {
                case .strength:         strengthMinutes += seconds / 60
                case .aerobic(let met): metHours += met * seconds / 3600
                case .notExercise:      break
                }
            }
            inputs.exercise = metHours / weeks
            inputs.strength = strengthMinutes / weeks
        }
        return inputs
    }

    private static func plausible(_ value: Double?, _ range: ClosedRange<Double>) -> Double? {
        value.flatMap { range.contains($0) ? $0 : nil }
    }
}

/// Sleep Regularity Index (Phillips 2017): how often someone is in the same state, asleep or awake, at the
/// same time on two consecutive days. 100 is the same schedule every day, 0 is random.
public enum SleepRegularityIndex {

    /// Pairs of consecutive days, both with sleep recorded, needed for a value.
    public static let minPairs = 14
    private static let epoch = 300
    private static let perDay = 86_400 / epoch

    /// Compares each 5-minute epoch of `from..<to` with the one 24 hours later. A 24-hour slice without any
    /// sleep is a night the strap was not worn, so the pairs that touch it are skipped.
    public static func compute(sleeps: [Range<Int>], from: Int, to: Int) -> Double? {
        let dayCount = (to - from) / 86_400
        guard dayCount > minPairs else { return nil }
        var asleep = [Bool](repeating: false, count: dayCount * perDay)
        for sleep in sleeps where sleep.upperBound > from && sleep.lowerBound < to {
            let first = max(0, (sleep.lowerBound - from) / epoch)
            let last = min(asleep.count, (sleep.upperBound - from) / epoch)
            if first < last { for i in first..<last { asleep[i] = true } }
        }
        let worn = (0..<dayCount).map { asleep[($0 * perDay)..<(($0 + 1) * perDay)].contains(true) }
        var same = 0, pairs = 0
        for day in 0..<(dayCount - 1) where worn[day] && worn[day + 1] {
            pairs += 1
            for i in (day * perDay)..<((day + 1) * perDay) where asleep[i] == asleep[i + perDay] { same += 1 }
        }
        guard pairs >= minPairs else { return nil }
        return -100 + 200 * Double(same) / Double(pairs * perDay)
    }
}

/// What a recorded workout counts as. Energy costs are rounded from the Compendium of Physical Activities.
public enum WorkoutLoad {

    public enum Kind: Equatable, Sendable {
        case aerobic(met: Double)
        case strength
        case notExercise
    }

    /// Matches the sport names the app stores, WHOOP's included. An unknown sport is placed from its heart
    /// rate (ACSM bands on an age-predicted maximum), or taken as light-to-moderate effort without one.
    public static func kind(sport: String, averageHeartRate: Double?, age: Double) -> Kind {
        let name = sport.lowercased()
        func has(_ words: [String]) -> Bool { words.contains { name.contains($0) } }

        if has(["strength", "weight", "bodybuilding", "powerlifting", "functional fitness", "crossfit",
                "kettlebell", "calisthenics", "lifting"]) { return .strength }
        if has(["sauna", "meditation", "massage", "ice bath", "breathwork", "nap", "commut", "driving",
                "gaming", "recovery", "air compression", "cooking", "public speaking"]) { return .notExercise }
        for (words, met) in costs where has(words) { return .aerobic(met: met) }

        guard let heart = averageHeartRate, heart > 0 else { return .aerobic(met: 4) }
        let share = heart / (208 - 0.7 * age)
        return .aerobic(met: share < 0.64 ? 3 : share < 0.77 ? 4.5 : 7.5)
    }

    /// First match wins, so the specific names come before the words they contain.
    private static let costs: [([String], Double)] = [
        (["table tennis", "ping pong"], 4), (["paddle tennis", "padel", "pickleball"], 6),
        (["treadmill walk", "walk", "dog"], 3.5), (["hik", "ruck", "snowshoe"], 6),
        (["run", "jog", "track"], 9.8), (["spin", "indoor cycle", "assault bike"], 8.5),
        (["cycl", "bik"], 7.5), (["row"], 7), (["swim", "water polo"], 6), (["elliptical"], 5),
        (["stair", "jump rope", "hiit", "interval"], 8), (["yoga", "stretch"], 2.5),
        (["pilates", "barre"], 3), (["box", "martial", "jiu", "judo", "karate", "wrestl", "fencing"], 7.5),
        (["tennis", "squash", "racquet", "soccer", "football", "rugby", "handball", "hockey", "lacrosse"], 7.2),
        (["basketball", "netball"], 6.5), (["badminton", "danc", "baseball", "softball", "cricket", "golf"], 5),
        (["volleyball", "snowboard"], 4.5), (["climb"], 7), (["ski", "skat"], 7),
        (["surf", "sail", "bowling"], 3), (["paddl", "kayak", "canoe"], 5),
    ]
}
