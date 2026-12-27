import XCTest
@testable import Strand

final class ShortMonthDayTests: XCTestCase {
    func testOrderFollowsTheLanguage() {
        XCTAssertEqual(shortMonthDay("2026-06-08", locale: Locale(identifier: "en_US")), "Jun 8")
        XCTAssertEqual(shortMonthDay("2026-06-08", locale: Locale(identifier: "fr_FR")), "8 juin")
    }

    func testEdgesOfTheYearKeepTheirDay() {
        let english = Locale(identifier: "en_US")
        XCTAssertEqual(shortMonthDay("2026-01-01", locale: english), "Jan 1")
        XCTAssertEqual(shortMonthDay("2026-12-31", locale: english), "Dec 31")
    }

    func testAnythingElseIsReturnedAsIs() {
        XCTAssertEqual(shortMonthDay("soon"), "soon")
    }
}
