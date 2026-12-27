import XCTest
@testable import StrandDesign

final class TrendSmoothingTests: XCTestCase {

    private func point(_ day: Int, _ value: Double, segment: String = "default") -> TrendPoint {
        TrendPoint(date: Date(timeIntervalSince1970: Double(day) * 86_400), value: value, segment: segment)
    }

    func testMeanIsTrailingOverSevenCalendarDays() {
        let points = (0..<10).map { point($0, Double($0)) }
        let means = TrendSmoothing.rollingMean(points).map(\.value)
        XCTAssertEqual(means.first, 0)
        XCTAssertEqual(means[6], 3)   // days 0...6
        XCTAssertEqual(means[9], 6)   // days 3...9
    }

    func testMissingDaysAreLeftOutRatherThanCountedAsZero() {
        let means = TrendSmoothing.rollingMean([point(0, 10), point(4, 20), point(8, 40)]).map(\.value)
        XCTAssertEqual(means, [10, 15, 30])
    }

    func testGapLongerThanTheWindowBreaksTheLineAndTheAverage() {
        let means = TrendSmoothing.rollingMean([point(0, 10), point(7, 20), point(15, 90)])
        XCTAssertEqual(means[0].segment, means[1].segment)
        XCTAssertNotEqual(means[1].segment, means[2].segment)
        XCTAssertEqual(means[2].value, 90)
    }

    func testExistingSegmentsAreNotAveragedTogether() {
        let means = TrendSmoothing.rollingMean([point(0, 10, segment: "a"), point(1, 30, segment: "b")])
        XCTAssertEqual(means.map(\.value), [10, 30])
        XCTAssertNotEqual(means[0].segment, means[1].segment)
    }

    func testAppliesToDailySeriesOnly() {
        XCTAssertTrue(TrendSmoothing.applies(to: (0..<30).map { point($0, 1) }))
        XCTAssertFalse(TrendSmoothing.applies(to: (0..<30).map { point($0 * 7, 1) }))
        XCTAssertFalse(TrendSmoothing.applies(to: (0..<3).map { point($0, 1) }))
    }
}
