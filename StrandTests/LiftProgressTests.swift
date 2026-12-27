import XCTest
@testable import Strand
import WhoopStore

/// The points and records an exercise's progress is drawn from.
final class LiftProgressTests: XCTestCase {

    private func logged(_ day: Int, _ sets: [(String, Double?, Int?, Bool)]) -> (session: LiftSessionRow, sets: [LiftSetRow]) {
        let id = "s\(day)", start = day * 86_400
        let session = LiftSessionRow(id: id, deviceId: "d", startTs: start, endTs: start + 3_600, sport: "Lift",
                                     programId: nil, programName: nil, sessionRpe: nil, note: nil)
        let rows = sets.enumerated().map { index, set in
            LiftSetRow(id: "\(id)-\(index)", deviceId: "d", sessionId: id, ord: index, exercise: set.0,
                       primaryMuscle: nil, secondaryMuscles: [], setIndex: index + 1, weightKg: set.1,
                       reps: set.2, rpe: nil, isWarmup: set.3, startTs: nil, endTs: nil, restSec: nil, note: nil)
        }
        return (session, rows)
    }

    func testOnePointPerSessionOldestFirstWithTheLatestExerciseLeading() {
        let all = LiftProgress.byExercise([logged(1, [("Row", 60, 8, false)]),
                                           logged(3, [("Bench", 80, 5, false), ("Bench", 82.5, 3, false)]),
                                           logged(2, [("Bench", 80, 4, false)])])
        XCTAssertEqual(all.map(\.exercise), ["Bench", "Row"])
        XCTAssertEqual(all[0].entries.map(\.sessionId), ["s2", "s3"])
        XCTAssertEqual(all[0].entries[1].heaviest?.weightKg, 82.5)
        XCTAssertEqual(all[0].entries[1].longest?.reps, 5)
    }

    func testWarmupsAndSetsNeverPerformedLeaveNoTrace() {
        let all = LiftProgress.byExercise([logged(1, [("Row", 200, 8, true), ("Row", 60, 8, false)]),
                                           logged(2, [("Row", 100, 0, false)]),
                                           logged(3, [("Curl", 20, 10, true)])])
        XCTAssertEqual(all.map(\.exercise), ["Row"])
        XCTAssertEqual(all[0].entries.map(\.sessionId), ["s1"])
        XCTAssertEqual(all[0].entries[0].heaviest?.weightKg, 60)
    }

    func testTheMeasureIsTheOneThatCoversTheMostSessions() {
        func measure(_ sets: [(Double?, Int?)]) -> LiftProgress.Measure? {
            LiftProgress.byExercise(sets.enumerated().map { logged($0.offset, [("X", $0.element.0, $0.element.1, false)]) })
                .first?.measure
        }
        XCTAssertEqual(measure([(60, 8), (62.5, 8)]), .estimatedOneRepMax)
        XCTAssertEqual(measure([(60, 20), (62.5, 8)]), .heaviestWeight)     // no estimate above 12 reps
        XCTAssertEqual(measure([(nil, 8), (nil, 9), (10, 5)]), .mostReps)
    }

    func testARecordBelongsToTheFirstSessionThatReachedIt() {
        let row = LiftProgress.byExercise([logged(1, [("Row", 60, 8, false)]), logged(2, [("Row", 70, 6, false)]),
                                           logged(3, [("Row", 70, 6, false)])])[0]
        XCTAssertEqual(row.record { $0.value(.heaviestWeight) }?.sessionId, "s2")
        XCTAssertEqual(row.record { $0.value(.mostReps) }?.sessionId, "s1")
    }
}
