import XCTest
import StrandAnalytics
@testable import Strand

/// A change chip takes its sign and colour from the figure it prints, and a behaviour effect names the
/// days it compared.
final class ChangeDirectionTests: XCTestCase {

    func testAMoveThatPrintsAsZeroIsUnchanged() {
        for delta in [0.0, -0.0, -0.3, 0.3, Double.nan] {
            XCTAssertEqual(ChangeDirection(delta, format: ChangeDirection.wholeNumber), .unchanged, "\(delta)")
        }
        XCTAssertEqual(ChangeDirection(-0.3, format: ChangeDirection.wholeNumber).sign, "")
    }

    func testAPrintableMoveKeepsItsSign() {
        XCTAssertEqual(ChangeDirection(-0.3, format: ChangeDirection.oneDecimal), .down)
        XCTAssertEqual(ChangeDirection(-0.3, format: ChangeDirection.oneDecimal).sign, "−")
        XCTAssertEqual(ChangeDirection(2, format: ChangeDirection.wholeNumber).sign, "+")
    }

    private func digestRow(this: Double, previous: Double) -> WeeklyMetricSummary {
        func stat(_ mean: Double) -> SeriesStat {
            SeriesStat(mean: mean, median: mean, min: mean, max: mean, stdev: 0, n: 5, slopePerDay: 0)
        }
        let delta = this - previous
        return WeeklyMetricSummary(
            metric: .charge,
            thisWeek: stat(this),
            weekOverWeek: PeriodComparison(current: stat(this), previous: stat(previous), delta: delta,
                                           pctChange: delta / previous * 100,
                                           direction: delta > 0 ? 1 : (delta < 0 ? -1 : 0)),
            baselineMean: nil, vsBaseline: nil)
    }

    func testWeeklyChipKeepsTheSignOfARealSubOnePercentMoveOnly() {
        XCTAssertEqual(WeeklyDigestChipStyle.direction(digestRow(this: 70, previous: 70)), .unchanged)
        XCTAssertEqual(WeeklyDigestChipStyle.direction(digestRow(this: 70 - 1e-12, previous: 70)), .unchanged)
        XCTAssertEqual(WeeklyDigestChipStyle.direction(digestRow(this: 69.8, previous: 70)), .down)
    }

    func testEveryLagHasItsOwnComparisonWording() {
        XCTAssertEqual(Set([0, 1, 2].map(EffectComparison.label(lag:))).count, 3)
    }
}
