import Foundation
import StrandAnalytics
import WhoopStore

/// How each exercise went from session to session: one point per session, and the records over all of them.
///
/// Pure, and built only from `LiftMetrics` figures and the logged sets, so every number can be checked against
/// the session it came from. Warm-ups never count, as everywhere else in the Lift Log.
struct LiftProgress: Equatable {

    /// What the exercise is followed by. One measure per exercise, so the line never mixes two.
    enum Measure: CaseIterable {
        case estimatedOneRepMax, heaviestWeight, mostReps
    }

    /// One exercise in one session.
    struct Entry: Equatable {
        var sessionId: String
        var startTs: Int
        var summary: LiftMetrics.ExerciseSummary
        /// The heaviest working set, and the most reps done with that weight.
        var heaviest: LiftSetRow?
        /// The working set with the most reps.
        var longest: LiftSetRow?

        func value(_ measure: Measure) -> Double? {
            switch measure {
            case .estimatedOneRepMax: return summary.bestEstimatedOneRepMaxKg
            case .heaviestWeight: return heaviest?.weightKg
            case .mostReps: return longest?.reps.map(Double.init)
            }
        }
    }

    var exercise: String
    /// Oldest first.
    var entries: [Entry]

    /// The estimated 1RM when it covers as many sessions as anything else does, then the weight, then the
    /// reps: an exercise done at high reps or without a weight still gets a line, and a complete one.
    var measure: Measure {
        func covered(_ measure: Measure) -> Int { entries.filter { $0.value(measure) != nil }.count }
        return Measure.allCases.reduce(.estimatedOneRepMax) { covered($1) > covered($0) ? $1 : $0 }
    }

    /// The first session that reached the highest value. A later tie is not a new record.
    func record(_ value: (Entry) -> Double?) -> Entry? {
        entries.reduce(nil) { best, entry in
            guard let v = value(entry) else { return best }
            guard let best, let b = value(best), b >= v else { return entry }
            return best
        }
    }

    /// Every exercise that has a working set, the most recently done first.
    static func byExercise(_ sessions: [(session: LiftSessionRow, sets: [LiftSetRow])]) -> [LiftProgress] {
        var byName: [String: LiftProgress] = [:]
        var names: [String] = []
        for (session, sets) in sessions.sorted(by: { $0.session.startTs > $1.session.startTs }) {
            for summary in LiftMetrics.perExercise(sets) where summary.workingSets > 0 {
                let name = summary.exercise
                let working = sets.filter {
                    $0.exercise == name && !$0.isWarmup && LiftMetrics.isPerformed(reps: $0.reps)
                }
                let entry = Entry(
                    sessionId: session.id, startTs: session.startTs, summary: summary,
                    heaviest: working.filter { ($0.weightKg ?? 0) > 0 }
                        .max { ($0.weightKg ?? 0, $0.reps ?? 0) < ($1.weightKg ?? 0, $1.reps ?? 0) },
                    longest: working.filter { $0.reps != nil }.max { ($0.reps ?? 0) < ($1.reps ?? 0) })
                if byName[name] == nil { names.append(name) }
                byName[name, default: LiftProgress(exercise: name, entries: [])].entries.insert(entry, at: 0)
            }
        }
        return names.compactMap { byName[$0] }
    }
}
