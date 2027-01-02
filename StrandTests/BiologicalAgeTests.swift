import XCTest
import WhoopStore
import StrandAnalytics
@testable import Strand

/// The app side of the Biological Age: which weeks are computed, and what reaches the store. The model
/// itself is covered by `BiologicalAgeEngineTests` and `BiologicalAgeHistoryTests` in StrandAnalytics.
@MainActor
final class BiologicalAgeTests: XCTestCase {
    private let device = "my-whoop"
    private let computed = "my-whoop-noop"

    private var paris: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        return calendar
    }

    private func date(_ day: String, hour: Int = 0) -> Date {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        return paris.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: hour))!
    }

    func testWeeksAreKeyedOnSaturdaysAndTheCurrentOneStopsToday() throws {
        // 2026-04-08 is a Wednesday: its week started on Saturday the 4th.
        let weeks = IntelligenceEngine.biologicalAgeWeeks(
            since: nil, now: date("2026-04-08", hour: 15), birth: date("1986-04-08"), calendar: paris)
        XCTAssertEqual(weeks.count, 13)
        XCTAssertEqual(weeks.map(\.key).suffix(2), ["2026-03-28", "2026-04-04"])

        let current = try XCTUnwrap(weeks.last)
        XCTAssertEqual(current.lastDay, "2026-04-08")
        XCTAssertEqual(current.firstDay, "2026-01-09")
        XCTAssertEqual(current.age, 40, accuracy: 0.01)
        // Ninety local days across the March clock change: one hour short of 90 × 24 h.
        XCTAssertEqual(current.startTs, Int(date("2026-01-09").timeIntervalSince1970))
        XCTAssertEqual(current.endTs - current.startTs, 90 * 86_400 - 3600)
        XCTAssertEqual(weeks[11].lastDay, "2026-04-03", "a past week ends on its Friday")
    }

    func testWeeksReachBackToTheFirstRecordedDay() {
        let now = date("2026-04-08")
        func weeks(_ first: String?) -> [IntelligenceEngine.BiologicalAgeWeek] {
            IntelligenceEngine.biologicalAgeWeeks(since: first, now: now, birth: date("1986-04-08"), calendar: paris)
        }
        XCTAssertEqual(weeks("2025-04-10").first?.key, "2025-04-05")
        XCTAssertEqual(weeks("2026-04-01").count, 13, "a short history still covers the live weeks")
    }

    private func withProfile(age: Int, _ body: () async throws -> Void) async throws {
        let defaults = UserDefaults.standard
        let keys = ["profile.dateOfBirth", "profile.age", "profile.sex", "intelligence.biologicalAge.signature"]
        let saved = keys.map { ($0, defaults.object(forKey: $0)) }
        defer { for (key, value) in saved { defaults.set(value, forKey: key) } }
        for key in keys { defaults.removeObject(forKey: key) }
        defaults.set(age, forKey: "profile.age")
        defaults.set("male", forKey: "profile.sex")
        try await body()
    }

    /// `count` nights ending last night, all alike.
    private func seed(_ store: WhoopStore, nights count: Int, restingHr: Int = 55) async throws {
        let calendar = Calendar.current, today = calendar.startOfDay(for: Date())
        var days: [DailyMetric] = [], sleeps: [CachedSleepSession] = []
        for back in 0..<count {
            let midnight = calendar.date(byAdding: .day, value: -back, to: today)!
            days.append(DailyMetric(
                day: Repository.localDayKey(midnight), totalSleepMin: 450, efficiency: 0.9, deepMin: 90,
                remMin: 90, lightMin: 270, disturbances: 0, restingHr: restingHr, avgHrv: 50, recovery: 60,
                strain: nil, exerciseCount: nil))
            sleeps.append(CachedSleepSession(
                startTs: Int(midnight.timeIntervalSince1970), endTs: Int(midnight.timeIntervalSince1970) + 27_000,
                efficiency: 0.9, restingHr: restingHr, avgHrv: 50, stagesJSON: nil))
        }
        _ = try await store.upsertDailyMetrics(days, deviceId: device)
        _ = try await store.upsertSleepSessions(sleeps, deviceId: device)
    }

    private func points(_ store: WhoopStore, _ key: String) async throws -> [MetricPoint] {
        try await store.metricSeries(deviceId: computed, key: key, from: "0000-01-01", to: "9999-12-31")
    }

    func testOneRefreshBanksTheWholeHistoryAndReplacesTheOldVitality() async throws {
        try await withProfile(age: 40) {
            let store = try await WhoopStore.inMemory()
            let repo = Repository(deviceId: device)
            repo.setStoreForTesting(store)
            let engine = IntelligenceEngine(repo: repo, profile: ProfileStore(), deviceId: device)
            try await seed(store, nights: 200)
            _ = try await store.upsertMetricSeries(
                [MetricPoint(day: "2020-01-04", key: "vitality", value: 99)], deviceId: computed)

            let reading = await engine.refreshBiologicalAge()
            let result = try XCTUnwrap(reading.result)
            XCTAssertEqual(reading.nights, 90)
            XCTAssertEqual(result.missing, [.steps, .exercise, .strength], "never recorded is unknown, not zero")
            XCTAssertLessThan(result.delta, 0, "55 bpm, 50 ms and a steady 7.5 h night are better than average")
            XCTAssertEqual(try XCTUnwrap(reading.previousDelta), result.delta, accuracy: 0.1)

            let ages = try await points(store, "bio_age"), vitality = try await points(store, "vitality")
            XCTAssertEqual(try XCTUnwrap(ages.last).value, result.biologicalAge, accuracy: 1e-9)
            XCTAssertEqual(try XCTUnwrap(vitality.last).value, result.vitality, accuracy: 1e-9)
            XCTAssertEqual(ages.map(\.day), vitality.map(\.day), "the old formula's point is gone")
            XCTAssertGreaterThan(ages.count, 24, "200 nights give a past, not only the live weeks")

            let seen = await repo.exploreSeries(key: "bio_age", source: "my-whoop")
            XCTAssertEqual(seen.last?.value, ages.last?.value, "Today and the detail screen read the same point")

            // A new date of birth moves every stored week, not only the recent ones.
            engine.profile.dateOfBirth = ProfileStore.dateOfBirth(forAge: 50)
            await engine.refreshBiologicalAge()
            let older = try await points(store, "bio_age")
            XCTAssertEqual(older.count, ages.count)
            XCTAssertGreaterThan(try XCTUnwrap(older.first).value, try XCTUnwrap(ages.first).value + 5)
        }
    }

    func testTooFewNightsGiveACountAndNoPoint() async throws {
        try await withProfile(age: 40) {
            let store = try await WhoopStore.inMemory()
            let repo = Repository(deviceId: device)
            repo.setStoreForTesting(store)
            let engine = IntelligenceEngine(repo: repo, profile: ProfileStore(), deviceId: device)
            try await seed(store, nights: 9)
            let reading = await engine.refreshBiologicalAge()
            XCTAssertNil(reading.result)
            XCTAssertEqual(reading.nights, 9)
            let stored = try await points(store, "bio_age")
            XCTAssertTrue(stored.isEmpty)
        }
    }

    func testNotReadyCopyCountsTheNightsLeft() {
        XCTAssertTrue(biologicalAgeNotReadyCopy(nights: 9, age: 40).contains("5"))
        XCTAssertTrue(biologicalAgeNotReadyCopy(nights: 13, age: 40).contains("1"))
        XCTAssertTrue(biologicalAgeNotReadyCopy(nights: 0, age: 15).contains("18"))
    }
}
