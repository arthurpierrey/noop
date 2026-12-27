import XCTest
@testable import Strand
import WhoopStore

/// Lines linked as a superset are alternated, set by set, until the group is done.
@MainActor
final class LiftSupersetTests: XCTestCase {

    /// Pull-ups and bench together, then a row on its own.
    private func plan(pullUps: Int = 3, bench: Int = 3) -> [LiftPlanItem] {
        [LiftPlanItem(exercise: "Pull-up", targetSets: pullUps, restSec: 120, supersetWithNext: true),
         LiftPlanItem(exercise: "Bench press", targetSets: bench, restSec: 90),
         LiftPlanItem(exercise: "Row", targetSets: 2, restSec: 60)]
    }

    private func slot(_ e: Int, _ s: Int) -> LiftSlot { LiftSlot(exerciseIndex: e, setIndex: s) }

    private func order(_ plan: [LiftPlanItem], oneTap: Bool) -> [LiftSlot] {
        var e = LiftSessionEngine(plan: plan, startTs: 0)
        var now = 0
        while !e.allCompleted { now += 10; e.advance(now: now, oneTap: oneTap) }
        return e.sets.map(\.slot)
    }

    func testASupersetAlternatesThenTheSessionMovesOn() {
        let expected = [slot(0, 1), slot(1, 1), slot(0, 2), slot(1, 2), slot(0, 3), slot(1, 3), slot(2, 1), slot(2, 2)]
        XCTAssertEqual(order(plan(), oneTap: false), expected)
        XCTAssertEqual(order(plan(), oneTap: true), expected)
    }

    func testAShorterExerciseDropsOutOfTheRound() {
        XCTAssertEqual(order(plan(pullUps: 3, bench: 1), oneTap: false).prefix(4),
                       [slot(0, 1), slot(1, 1), slot(0, 2), slot(0, 3)])
    }

    func testEachRestIsTheFinishedLinesOwnAndTheNextSetIsNamed() {
        var e = LiftSessionEngine(plan: plan(), startTs: 0)
        e.advance(now: 10)
        XCTAssertEqual(e.upcomingSlot, slot(1, 1))
        e.advance(now: 40)
        XCTAssertEqual(e.stage, .resting(slot(0, 1), endsAt: 160))
        XCTAssertEqual(e.upcomingSlot, slot(1, 1))
        e.advance(now: 160); e.advance(now: 200)
        XCTAssertEqual(e.stage, .resting(slot(1, 1), endsAt: 290))
    }

    func testAnExerciseAddedMidSessionJoinsNoSuperset() {
        var e = LiftSessionEngine(plan: [LiftPlanItem(exercise: "Row", supersetWithNext: true)], startTs: 0)
        XCTAssertEqual(e.supersetGroup(of: 0), 0...0)
        e.addExercise(LiftPlanItem(exercise: "Curl"))
        XCTAssertEqual(e.supersetGroup(of: 0), 0...0)
    }

    func testTheLinkSurvivesARelaunch() throws {
        let e = LiftSessionEngine(plan: plan(), startTs: Int(Date().timeIntervalSince1970))
        let saved = LiftSessionPersistence.snapshot(engine: e, programId: nil, programName: nil,
                                                    pendingValues: [:], pendingWarmups: [])
        let back = try XCTUnwrap(LiftSessionPersistence.decode(LiftSessionPersistence.encode(saved)))
        XCTAssertEqual(LiftSessionPersistence.engine(from: back).plan, e.plan)
    }

    // MARK: - The links of a program

    func testRemovingTheMiddleLineJoinsTheOthers() {
        XCTAssertEqual(LiftSupersets.rearranged(["a", "b"], from: ["a", "b", "c", "d"], to: ["a", "c", "d"]), ["a"])
    }

    func testALineMovedAwayLeavesItsSuperset() {
        XCTAssertEqual(LiftSupersets.rearranged(["a"], from: ["a", "b", "c"], to: ["a", "c", "b"]), [])
        XCTAssertEqual(LiftSupersets.rearranged(["a"], from: ["a", "b", "c"], to: ["b", "a", "c"]), ["b"])
    }

    func testSavingOneProgramLeavesTheOthersAlone() throws {
        let suite = "LiftSupersetTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        LiftSupersets.save(["a"], lines: ["a", "b"], in: defaults)
        LiftSupersets.save(["x", "z"], lines: ["x", "y", "z"], in: defaults)
        XCTAssertEqual(LiftSupersets.load(defaults), ["a", "x"])
        LiftSupersets.save([], lines: ["b"], previous: ["a", "b"], in: defaults)
        XCTAssertEqual(LiftSupersets.load(defaults), ["x"])
    }
}
