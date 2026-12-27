#if !os(watchOS)
// `TrendPoint` belongs to `TrendChart`, which the watch does not build.
import Foundation

/// The rolling mean a long-window `TrendChart` leads with, so a season of daily readings reads as a shape
/// rather than a row of spikes. Pure and display-only: statistics keep reading the daily points.
public enum TrendSmoothing {

    /// The averaging window, in calendar days.
    public static let windowDays = 7

    /// Whether a series is close enough to daily for a weekly mean to mean anything. A weekly or occasional
    /// metric (weight, VO₂max) would mostly average single readings and break into dots, so it is left alone.
    public static func applies(to points: [TrendPoint]) -> Bool {
        guard points.count > windowDays else { return false }
        let dates = points.map(\.date).sorted()
        let gaps = zip(dates.dropFirst(), dates).map { dayGap(from: $1, to: $0) }.sorted()
        return gaps[gaps.count / 2] <= 2
    }

    /// The daily points with their segments split wherever more than `windowDays` passed without a reading,
    /// so neither the daily line nor the mean is drawn across the hole.
    public static func splitAtGaps(_ points: [TrendPoint]) -> [TrendPoint] {
        var run = 0
        var previous: TrendPoint?
        return points.sorted { $0.date < $1.date }.map { point in
            if let previous,
               previous.segment != point.segment || dayGap(from: previous.date, to: point.date) > windowDays {
                run += 1
            }
            previous = point
            return TrendPoint(date: point.date, value: point.value, segment: "\(point.segment)#\(run)")
        }
    }

    /// Trailing mean: each point averages the readings of its own segment from the `windowDays` calendar
    /// days ending on it. A missing day is left out of the average, never counted as zero.
    public static func rollingMean(_ points: [TrendPoint]) -> [TrendPoint] {
        let daily = splitAtGaps(points)
        var start = 0
        return daily.indices.map { index in
            let point = daily[index]
            while daily[start].segment != point.segment
                    || dayGap(from: daily[start].date, to: point.date) >= windowDays {
                start += 1
            }
            let window = daily[start...index]
            let mean = window.reduce(0) { $0 + $1.value } / Double(window.count)
            return TrendPoint(date: point.date, value: mean, segment: point.segment)
        }
    }

    /// Whole days between two instants, rounded so a 23 or 25 hour daylight-saving day still counts as one.
    private static func dayGap(from: Date, to: Date) -> Int {
        Int((to.timeIntervalSince(from) / 86_400).rounded())
    }
}
#endif
