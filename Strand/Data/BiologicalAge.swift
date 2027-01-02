import Foundation
import StrandAnalytics
import WhoopStore

/// Biological Age: gathers the last 90 days, runs `BiologicalAgeEngine`, and banks one point per week.
///
/// The single reader and writer of the age. The weekly pass, the Health screen and the metric detail all go
/// through `refreshBiologicalAge`, so the number on Today is the one Health explains.
extension IntelligenceEngine {

    struct BiologicalAgeReading: Sendable {
        /// nil until the window holds enough nights.
        var result: BiologicalAgeEngine.Result?
        /// Nights with a sleeping heart rate in the current window.
        var nights: Int
        /// The gap to the calendar age one full window earlier, when it was computable.
        var previousDelta: Double?
    }

    /// One weekly point: the Saturday it is stored under and the 90 days it averages.
    struct BiologicalAgeWeek: Equatable, Sendable {
        var key: String
        var firstDay: String
        var lastDay: String
        var startTs: Int
        var endTs: Int
        var age: Double
    }

    nonisolated static let biologicalAgeKey = "bio_age"
    private nonisolated static let signatureKey = "intelligence.biologicalAge.signature"
    /// Bump when the model changes, so the stored weeks are rebuilt with it.
    private nonisolated static let modelVersion = 1
    /// Weeks a late sync, an edited night or a new workout can still move.
    private nonisolated static let liveWeeks = BiologicalAgeHistory.averagedDays / 7 + 1

    /// Recomputes the recent weeks and returns the current reading. Rebuilds every past week when the model,
    /// the date of birth, the sex or the imported history changed since the last rebuild.
    @discardableResult
    func refreshBiologicalAge() async -> BiologicalAgeReading {
        guard let store = await repo.storeHandle(),
              let imported = try? await store.dailyMetrics(
                deviceId: deviceId, from: "0000-01-01", to: "9999-12-31") else { return .init(nights: 0) }
        let computedId = deviceId + "-noop"
        let birth = profile.dateOfBirth, sex = profile.sex
        let now = Date()

        let signature = "\(Self.modelVersion)|\(Int(birth.timeIntervalSince1970) / 86_400)|\(sex)"
            + "|\(imported.first?.day ?? "-")|\(imported.count)"
        let rebuild = UserDefaults.standard.string(forKey: Self.signatureKey) != signature

        let days = rebuild ? 4000 : (Self.liveWeeks + 1) * 7 + BiologicalAgeHistory.averagedDays
        let history = await biologicalAgeHistory(days: days, now: now)
        // Nothing read is no reason to drop the weeks already stored.
        guard !history.days.isEmpty else { return .init(nights: 0) }
        let (readings, nights) = await Task.detached(priority: .utility) {
            let first = history.days.first?.day
            let weeks = Self.biologicalAgeWeeks(since: rebuild ? first : nil, now: now, birth: birth)
            let readings = weeks.map { week in
                (week, history.inputs(firstDay: week.firstDay, lastDay: week.lastDay, startTs: week.startTs,
                                      endTs: week.endTs, age: week.age, sex: sex)
                    .flatMap(BiologicalAgeEngine.compute))
            }
            let nights = weeks.last.map { history.nights(from: $0.firstDay, to: $0.lastDay) } ?? 0
            return (readings, nights)
        }.value

        let points = readings.flatMap { week, result -> [MetricPoint] in
            guard let result else { return [] }
            return [MetricPoint(day: week.key, key: Self.biologicalAgeKey, value: result.biologicalAge),
                    MetricPoint(day: week.key, key: "vitality", value: result.vitality)]
        }
        do {
            if rebuild {
                // Vitality used to come from another formula: none of its old points may survive beside the age.
                _ = try await store.deleteMetricSeries(deviceId: computedId, key: "vitality")
                _ = try await store.deleteMetricSeries(deviceId: computedId, key: Self.biologicalAgeKey)
            }
            _ = try await store.upsertMetricSeries(points, deviceId: computedId)
            UserDefaults.standard.set(signature, forKey: Self.signatureKey)
        } catch {
            diagnosticSink?("biological age: weekly points not saved, will retry", nil)
        }

        let windowWeeks = BiologicalAgeHistory.averagedDays / 7
        let previous = readings.count > windowWeeks ? readings[readings.count - 1 - windowWeeks].1 : nil
        return .init(result: readings.last?.1, nights: nights, previousDelta: previous?.delta)
    }

    private func biologicalAgeHistory(days: Int, now: Date) async -> BiologicalAgeHistory {
        let calendar = Calendar.current
        let today = Self.dayKey(now, calendar)
        let from = Self.dayKey(calendar.date(byAdding: .day, value: -days, to: now) ?? now, calendar)
        async let dailyRows = repo.dailyMetrics(fromDay: from, toDay: today)
        async let heartRows = repo.exploreSeries(key: "rhr_primary_session", source: "my-whoop", days: days)
        async let stepRows = repo.resolvedSteps(from: from, to: today)
        async let sleepRows = repo.allSleepSessions(days: days)
        async let workoutRows = repo.workoutRows(days: days)

        // `restingHr` is an import's own resting rate or, for strap-scored days, the night's lowest five
        // minutes. The primary-session mean is the comparable figure wherever the strap has it (#1169).
        let heart = Dictionary(await heartRows.map { ($0.day, $0.value) }, uniquingKeysWith: { _, last in last })
        // Today's count is still climbing.
        let steps = Dictionary(await stepRows.values.filter { $0.day < today }.map { ($0.day, $0.value) },
                               uniquingKeysWith: { _, last in last })
        var byDay: [String: BiologicalAgeHistory.Day] = [:]
        for row in await dailyRows {
            byDay[row.day] = .init(day: row.day, sleepingHeartRate: heart[row.day] ?? row.restingHr.map(Double.init),
                                   hrv: row.avgHrv, sleepHours: row.totalSleepMin.map { $0 / 60 })
        }
        for (day, value) in steps { byDay[day, default: .init(day: day)].steps = value }

        return .init(
            days: byDay.values.sorted { $0.day < $1.day },
            sleeps: await sleepRows.compactMap { $0.effectiveStartTs < $0.endTs ? $0.effectiveStartTs..<$0.endTs : nil },
            workouts: await workoutRows.map {
                .init(start: $0.startTs, seconds: $0.durationS ?? Double($0.endTs - $0.startTs),
                      // An imported lifting log names the routine, not the sport.
                      sport: $0.source == "lifting" ? "Strength" : $0.sport,
                      averageHeartRate: $0.avgHr.map(Double.init))
            })
    }

    /// The weeks to compute, oldest first: from the Saturday on or before `since`, or only the live ones.
    /// A week runs Saturday to Friday and its point averages the 90 days up to its last day, or up to today.
    nonisolated static func biologicalAgeWeeks(since firstDay: String?, now: Date, birth: Date,
                                               calendar: Calendar = .current) -> [BiologicalAgeWeek] {
        let today = calendar.startOfDay(for: now)
        func saturday(_ date: Date) -> Date {
            calendar.date(byAdding: .day, value: -(calendar.component(.weekday, from: date) % 7), to: date) ?? date
        }
        var start = calendar.date(byAdding: .day, value: -7 * (liveWeeks - 1), to: saturday(today)) ?? today
        if let firstDay, let first = dayFormatter(calendar).date(from: firstDay) { start = min(start, saturday(first)) }

        let format = dayFormatter(calendar)
        var weeks: [BiologicalAgeWeek] = []
        while start <= today {
            guard let friday = calendar.date(byAdding: .day, value: 6, to: start),
                  let next = calendar.date(byAdding: .day, value: 7, to: start) else { break }
            let last = min(friday, today)
            guard let windowStart = calendar.date(byAdding: .day, value: 1 - BiologicalAgeHistory.averagedDays, to: last),
                  let windowEnd = calendar.date(byAdding: .day, value: 1, to: last) else { break }
            weeks.append(.init(key: format.string(from: start), firstDay: format.string(from: windowStart),
                               lastDay: format.string(from: last),
                               startTs: Int(windowStart.timeIntervalSince1970),
                               endTs: Int(windowEnd.timeIntervalSince1970),
                               age: last.timeIntervalSince(birth) / (365.25 * 86_400)))
            start = next
        }
        return weeks
    }

    private nonisolated static func dayKey(_ date: Date, _ calendar: Calendar) -> String {
        dayFormatter(calendar).string(from: date)
    }

    private nonisolated static func dayFormatter(_ calendar: Calendar) -> DateFormatter {
        let format = DateFormatter()
        format.calendar = calendar; format.timeZone = calendar.timeZone
        format.locale = Locale(identifier: "en_US_POSIX"); format.dateFormat = "yyyy-MM-dd"
        return format
    }
}
