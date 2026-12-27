import XCTest
@testable import Strand

/// The default Today names each vital once, and a layout saved under the earlier defaults does not move.
final class TodayDefaultLayoutTests: XCTestCase {

    private func scratchDefaults() throws -> UserDefaults {
        let suite = "TodayDefaultLayoutTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return defaults
    }

    func testDefaultsDoNotRepeatHeroScoresOrVitals() {
        XCTAssertTrue(Set(KeyMetric.defaultSelection).isDisjoint(with: [.charge, .effort, .rest]))
        XCTAssertTrue(KeyMetric.defaultSelection.contains(.hrv))
        XCTAssertTrue(KeyMetric.defaultSelection.contains(.restingHr))
        XCTAssertTrue(Set(DashboardCard.defaultSelection).isDisjoint(with: [.hrv, .restingHr]))
        XCTAssertEqual(TodaySection.defaultHidden, [.recoveryVitals])
    }

    func testUntouchedInstallStoresNothing() throws {
        let defaults = try scratchDefaults()
        TodayLayoutPrefs.preserveSavedLayout(defaults: defaults)
        XCTAssertNil(defaults.object(forKey: TodayLayoutPrefs.hiddenKey))
        XCTAssertNil(defaults.object(forKey: KeyMetricPrefs.layoutKey))
        XCTAssertNil(defaults.object(forKey: DashboardCardPrefs.selectionKey))
    }

    func testCustomisedInstallKeepsTheEarlierDefaultsForTheRest() throws {
        let defaults = try scratchDefaults()
        defaults.set("hrv,steps", forKey: KeyMetricPrefs.layoutKey)
        TodayLayoutPrefs.preserveSavedLayout(defaults: defaults)
        XCTAssertEqual(defaults.string(forKey: KeyMetricPrefs.layoutKey), "hrv,steps")
        XCTAssertEqual(defaults.string(forKey: TodayLayoutPrefs.hiddenKey), "")
        XCTAssertEqual(DashboardCardPrefs.decodeEnabled(defaults.string(forKey: DashboardCardPrefs.selectionKey) ?? ""),
                       [.stress, .fitnessAge, .vitality, .hrv, .restingHr])
    }

    /// The pin runs once: a layout first saved afterwards is left exactly as the editor wrote it.
    func testPinRunsOnce() throws {
        let defaults = try scratchDefaults()
        TodayLayoutPrefs.preserveSavedLayout(defaults: defaults)
        defaults.set("hrv", forKey: KeyMetricPrefs.layoutKey)
        TodayLayoutPrefs.preserveSavedLayout(defaults: defaults)
        XCTAssertNil(defaults.object(forKey: DashboardCardPrefs.selectionKey))
    }
}
