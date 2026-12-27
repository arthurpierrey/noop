import XCTest
@testable import Strand
import WhoopStore

/// One tap per set: a tap marks the set done and starts its rest, with no tap to start it first.
@MainActor
final class LiftSessionOneTapTests: XCTestCase {

    private func plan() -> [LiftPlanItem] {
        [LiftPlanItem(exercise: "Bench press", targetSets: 2, restSec: 60, targetRepsLow: 10,
                      targetWeightKg: 50, programItemId: "bench"),
         LiftPlanItem(exercise: "Row", targetSets: 1, restSec: 90, targetRepsLow: 12, programItemId: "row")]
    }

    private func slot(_ e: Int, _ s: Int) -> LiftSlot { LiftSlot(exerciseIndex: e, setIndex: s) }

    override func tearDown() {
        LiftSessionPersistence.clear()
        super.tearDown()
    }

    func testOneTapFinishesEachSetInTurn() {
        var e = LiftSessionEngine(plan: plan(), startTs: 0)
        e.advance(now: 40, oneTap: true)
        XCTAssertEqual(e.stage, .resting(slot(0, 1), endsAt: 100))
        e.advance(now: 140, oneTap: true)
        XCTAssertEqual(e.stage, .resting(slot(0, 2), endsAt: 200))
        e.advance(now: 260, oneTap: true)
        XCTAssertEqual(e.stage, .resting(slot(1, 1), endsAt: 350))
        XCTAssertTrue(e.allCompleted)
        e.advance(now: 400, oneTap: true)
        XCTAssertEqual(e.sets.count, 3)
    }

    /// Neither the start of the set nor the rest before it was measured, so neither is claimed.
    func testAnUnstartedSetHasNoStartAndLeavesTheRestBeforeItBlank() {
        var e = LiftSessionEngine(plan: plan(), startTs: 0)
        e.advance(now: 40, oneTap: true)
        e.advance(now: 140, oneTap: true)
        XCTAssertNil(e.recordedSet(for: slot(0, 1))?.startTs)
        XCTAssertEqual(e.recordedSet(for: slot(0, 1))?.endTs, 40)
        XCTAssertNil(e.recordedSet(for: slot(0, 1))?.restSec)
    }

    func testASetAlreadyRunningIsClosedWithItsTiming() {
        var e = LiftSessionEngine(plan: plan(), startTs: 0)
        e.advance(now: 10)
        e.advance(now: 50, oneTap: true)
        XCTAssertEqual(e.recordedSet(for: slot(0, 1))?.startTs, 10)
        XCTAssertEqual(e.recordedSet(for: slot(0, 1))?.endTs, 50)
    }

    func testAnyPendingRowCanBeTickedAndADoneOneIsLeftAlone() {
        var e = LiftSessionEngine(plan: plan(), startTs: 0)
        e.complete(slot(1, 1), now: 30)
        XCTAssertEqual(e.stage, .resting(slot(1, 1), endsAt: 120))
        let before = e
        e.complete(slot(1, 1), now: 60)
        XCTAssertEqual(e, before)
        e.undo()
        XCTAssertTrue(e.sets.isEmpty)
    }

    func testNumbersAndWarmUpsSetInAdvanceLandOnTheTickedSet() {
        let c = LiftSessionController(buzz: { _ in }, setStrapHandler: { _ in }, oneTap: { true })
        c.start(plan: plan(), programId: "p", programName: nil)
        c.updateSet(slot(0, 1), weightKg: 30, reps: 12, rpe: nil, isWarmup: false)
        c.setWarmup(slot(0, 1), true)
        c.advance()
        let set = c.engine?.recordedSet(for: slot(0, 1))
        XCTAssertEqual(set?.weightKg, 30)
        XCTAssertEqual(set?.reps, 12)
        XCTAssertEqual(set?.isWarmup, true)
    }

    /// A ticked set moves the program's targets although it was never started.
    func testATickedSetCountsForTheProgram() {
        let c = LiftSessionController(buzz: { _ in }, setStrapHandler: { _ in }, oneTap: { true })
        c.start(plan: plan(), programId: "p", programName: nil)
        c.updateSet(slot(0, 1), weightKg: 60, reps: 8, rpe: nil, isWarmup: false)
        c.advance()
        c.finish()
        let row = LiftProgramItemRow(id: "bench", deviceId: "d", programId: "p", ord: 0, exercise: "Bench press",
                                     targetSets: 2, targetRepsLow: 10, targetRepsHigh: nil, targetRpe: nil,
                                     targetWeightKg: 50, restSec: 60, note: nil)
        let after = LiftSessionController.applyingHeaviestSets(c.setsToSave(unfinished: .complete),
                                                               plan: plan(), to: [row])
        XCTAssertEqual(after.first?.targetWeightKg, 60)
        XCTAssertEqual(after.first?.targetRepsLow, 8)
    }

    func testAnUnstartedSetSurvivesARelaunch() throws {
        var e = LiftSessionEngine(plan: plan(), startTs: Int(Date().timeIntervalSince1970))
        e.advance(now: e.startTs + 40, oneTap: true)
        let saved = LiftSessionPersistence.snapshot(engine: e, programId: nil, programName: nil,
                                                    pendingValues: [:], pendingWarmups: [])
        let back = try XCTUnwrap(LiftSessionPersistence.decode(LiftSessionPersistence.encode(saved)))
        XCTAssertEqual(LiftSessionPersistence.engine(from: back).sets, e.sets)
    }
}
