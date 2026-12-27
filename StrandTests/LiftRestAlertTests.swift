import XCTest
@testable import Strand

/// What a running rest announces, and what "+30 s" does to it.
@MainActor
final class LiftRestAlertTests: XCTestCase {

    private var alerts: [LiftSessionController.RestAlert?] = []

    private func controller() -> LiftSessionController {
        LiftSessionController(buzz: { _ in }, setStrapHandler: { _ in }, oneTap: { true },
                              restAlert: { [unowned self] in alerts.append($0) })
    }

    override func tearDown() {
        LiftSessionPersistence.clear()
        super.tearDown()
    }

    func testMoreTimeIsAddedToTheRestStillToRun() {
        var e = LiftSessionEngine(plan: [LiftPlanItem(exercise: "Row", targetSets: 2, restSec: 60)], startTs: 0)
        e.extendRest(by: 30, now: 5)
        XCTAssertEqual(e.stage, .warmup)
        e.advance(now: 10, oneTap: true)
        e.extendRest(by: 30, now: 20)
        XCTAssertEqual(e.restRemaining(now: 20), 80)
        e.extendRest(by: 30, now: 200)              // over for 100 s: counted from now
        XCTAssertEqual(e.restRemaining(now: 200), 30)
        e.undo()
        XCTAssertEqual(e.restRemaining(now: 20), 80)
    }

    func testARestIsAnnouncedWithTheSetItLeadsTo() {
        let c = controller()
        c.start(plan: [LiftPlanItem(exercise: "Row", targetSets: 2, restSec: 60)], programId: nil, programName: nil)
        c.advance()
        XCTAssertEqual(alerts.last??.next, LiftSessionController.nextLine(c.engine!))
        let first = alerts.last??.endsAt ?? 0
        c.extendRest()
        XCTAssertEqual(alerts.last??.endsAt, first + LiftSessionController.restExtensionSec)
    }

    func testNothingIsAnnouncedAfterTheLastSetOrOnceTheSessionIsGone() {
        let c = controller()
        c.start(plan: [LiftPlanItem(exercise: "Row", targetSets: 2, restSec: 60)], programId: nil, programName: nil)
        c.advance()
        XCTAssertNotNil(alerts.last ?? nil)
        c.advance()
        XCTAssertNil(alerts.last ?? nil)
        c.undo()
        XCTAssertNotNil(alerts.last ?? nil)
        c.discard()
        XCTAssertNil(alerts.last ?? nil)
    }
}
