import SwiftUI
import StrandDesign
import StrandAnalytics
import WhoopStore

/// The one age on the Health screen: how old the last 90 days look, and what each measurement adds or
/// removes, in years. Depends on `repo`, `profile` and `intelligence` only, so live heart rate never
/// re-renders it. Method and sources: docs/BIOLOGICAL_AGE.md.
struct BiologicalAgeSection: View {
    @EnvironmentObject var repo: Repository
    @EnvironmentObject var profile: ProfileStore
    @EnvironmentObject var intelligence: IntelligenceEngine

    @State private var reading: IntelligenceEngine.BiologicalAgeReading?
    @State private var vo2max: Double?
    @State private var vo2maxEstimator: Vo2MaxEstimator?

    /// One item-driven sheet: two stacked `.sheet` modifiers race on macOS.
    private enum Sheet: String, Identifiable {
        case trend, vo2max, settings
        var id: String { rawValue }
    }
    @State private var sheet: Sheet?

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            SectionHeader("Biological Age", overline: "Last 90 days")
            if let reading {
                if let result = reading.result {
                    card(result, previousDelta: reading.previousDelta)
                } else {
                    ComingSoon(what: "\(biologicalAgeNotReadyCopy(nights: reading.nights, age: profile.age))",
                               symbol: DashboardCard.fitnessAge.icon)
                }
            } else {
                ComingSoon(what: "Reading your Biological Age…", symbol: DashboardCard.fitnessAge.icon)
            }
            if let vo2max { vo2maxCard(vo2max) }
        }
        .sheet(item: $sheet) { which in
            NavigationStack { destination(which) }
            #if os(macOS)
            .frame(width: 900, height: 820)
            #endif
        }
        .task(id: loadKey) { await load() }
    }

    /// Editing the date of birth or the sex moves the age at once.
    private var loadKey: String {
        "\(repo.refreshSeq)|\(profile.dateOfBirth.timeIntervalSince1970)|\(profile.sex)"
    }

    private func load() async {
        reading = await intelligence.refreshBiologicalAge()
        let resolution = await repo.resolvedSeries(key: "vo2max_est", source: "my-whoop")
        guard let latest = resolution.points.last else { vo2max = nil; vo2maxEstimator = nil; return }
        vo2max = latest.value
        vo2maxEstimator = await repo.scoreProvenanceTag(
            resolvedSource: latest.source, day: latest.day, metricKey: "vo2max_est")
            .flatMap { Vo2MaxEstimator(rawValue: $0) }
    }

    @ViewBuilder private func destination(_ which: Sheet) -> some View {
        switch which {
        case .trend:  metricDetail(IntelligenceEngine.biologicalAgeKey)
        case .vo2max: metricDetail("vo2max_est")
        case .settings:
            #if os(iOS)
            SettingsView(page: .profile)
            #else
            SettingsView()
            #endif
        }
    }

    @ViewBuilder private func metricDetail(_ key: String) -> some View {
        if let metric = MetricCatalog.all.first(where: { $0.key == key }) { MetricDetailView(metric: metric) }
    }

    // MARK: - Card

    private func card(_ result: BiologicalAgeEngine.Result, previousDelta: Double?) -> some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space4) {
            hero(result, previousDelta: previousDelta)
            Divider().overlay(StrandPalette.hairline)
            BiologicalAgeBreakdown(result: result)
        }
        .padding(NoopMetrics.space5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { FrostedCardSurface(tint: StrandPalette.chargeColor, cornerRadius: NoopMetrics.cardRadius) }
        .clipShape(RoundedRectangle(cornerRadius: NoopMetrics.cardRadius, style: .continuous))
    }

    private func hero(_ result: BiologicalAgeEngine.Result, previousDelta: Double?) -> some View {
        Button { sheet = .trend } label: {
            HStack(alignment: .center, spacing: NoopMetrics.space5) {
                ZStack {
                    // Half full is the average adult, fuller is younger.
                    LiquidVessel(value: result.vitality / 100, tint: StrandPalette.chargeColor,
                                 animated: true, tapPassesThrough: true)
                        .frame(width: 96, height: 96)
                    CountUpNumber(value: result.biologicalAge, font: StrandFont.rounded(30), decimals: 1)
                        .foregroundStyle(StrandPalette.textPrimary)
                        .readoutShadow()
                        .allowsHitTesting(false)
                }
                BiologicalAgeSummary(result: result, previousDelta: previousDelta)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(StrandPalette.textTertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(LiquidPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Biological Age \(AgeText.decimal(result.biologicalAge)). \(AgeText.gap(result)). Tap to see the trend.")
    }

    // MARK: - VO₂max

    /// Its own reading, outside the age: it is estimated from the same resting heart rate, so counting it
    /// too would count that heart rate twice.
    private func vo2maxCard(_ value: Double) -> some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space3) {
            Button { sheet = .vo2max } label: {
                HStack(spacing: NoopMetrics.space3) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("VO₂max").font(StrandFont.body).foregroundStyle(StrandPalette.textPrimary)
                        Text("\(String(localized: "On-device")) · \(vo2MaxEstimatorDisplayName(vo2maxEstimator))")
                            .font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
                    }
                    Spacer(minLength: NoopMetrics.space2)
                    Text(verbatim: "\(Int(value.rounded())) ml/kg/min")
                        .font(StrandFont.number(17)).foregroundStyle(StrandPalette.textPrimary)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(StrandPalette.textTertiary)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(LiquidPressStyle())
            if profile.waistCm <= 0 {
                Button { sheet = .settings } label: {
                    Text("Add your waist for a more accurate VO₂max")
                        .font(StrandFont.footnote).foregroundStyle(StrandPalette.accent)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens Settings to add your waist measurement")
            }
        }
        .padding(NoopMetrics.space5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { FrostedCardSurface(tint: StrandPalette.chargeColor, cornerRadius: NoopMetrics.cardRadius) }
        .clipShape(RoundedRectangle(cornerRadius: NoopMetrics.cardRadius, style: .continuous))
    }
}

/// How the age compares with the calendar: the gap, the margin, and the same gap three months ago.
private struct BiologicalAgeSummary: View {
    let result: BiologicalAgeEngine.Result
    let previousDelta: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space1) {
            Text(AgeText.gap(result))
                .font(StrandFont.subhead)
                .foregroundStyle(StrandPalette.textPrimary)
            Text("Real age \(AgeText.decimal(result.chronologicalAge)) · margin ± \(AgeText.decimal(result.margin))")
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textSecondary)
            if let previousDelta {
                Text("3 months ago: \(AgeText.signed(previousDelta)) yrs")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textTertiary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// What the age is made of, under its trend. Today's card opens the trend, so the reasons belong there too.
struct BiologicalAgeBreakdownCard: View {
    let reading: IntelligenceEngine.BiologicalAgeReading

    var body: some View {
        if let result = reading.result {
            NoopCard {
                VStack(alignment: .leading, spacing: NoopMetrics.space4) {
                    BiologicalAgeSummary(result: result, previousDelta: reading.previousDelta)
                    Divider().overlay(StrandPalette.hairline)
                    BiologicalAgeBreakdown(result: result)
                }
            }
        }
    }
}

/// Each measurement with the years it adds or removes, then the method.
private struct BiologicalAgeBreakdown: View {
    let result: BiologicalAgeEngine.Result
    @State private var showMethod = false

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space4) {
            HStack {
                Text("What moves it")
                Spacer()
                Text("Years")
            }
            .font(StrandFont.footnote)
            .foregroundStyle(StrandPalette.textTertiary)
            ForEach(result.contributions, id: \.factor) { contributionRow($0) }
            ForEach(result.missing, id: \.self) { missingRow($0) }
            Divider().overlay(StrandPalette.hairline)
            method
        }
    }

    private func contributionRow(_ c: BiologicalAgeEngine.Contribution) -> some View {
        HStack(spacing: NoopMetrics.space3) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title(c.factor)).font(StrandFont.body).foregroundStyle(StrandPalette.textPrimary)
                Text(valueText(c)).font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
            }
            Spacer(minLength: NoopMetrics.space2)
            YearsBar(years: c.years).frame(width: 64, height: 6)
            Text(AgeText.signed(c.years))
                .font(StrandFont.number(17))
                .foregroundStyle(StrandPalette.textPrimary)
                .frame(width: 46, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title(c.factor)), \(valueText(c)): \(AgeText.signed(c.years)) yrs")
    }

    private func missingRow(_ factor: BiologicalAgeEngine.Factor) -> some View {
        HStack {
            Text(title(factor)).font(StrandFont.body).foregroundStyle(StrandPalette.textTertiary)
            Spacer(minLength: NoopMetrics.space2)
            Text("Not enough data").font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
        }
        .accessibilityElement(children: .combine)
    }

    private func title(_ factor: BiologicalAgeEngine.Factor) -> String {
        switch factor {
        case .sleepingHeartRate: return String(localized: "Heart rate asleep")
        case .hrv:               return String(localized: "HRV")
        case .steps:             return String(localized: "Steps")
        case .exercise:          return String(localized: "Exercise")
        case .strength:          return String(localized: "Strength training")
        case .sleepDuration:     return String(localized: "Sleep duration")
        case .sleepRegularity:   return String(localized: "Sleep regularity")
        }
    }

    private func valueText(_ c: BiologicalAgeEngine.Contribution) -> String {
        let whole = Int(c.value.rounded())
        switch c.factor {
        case .sleepingHeartRate: return String(localized: "\(whole) bpm")
        case .hrv:               return String(localized: "\(whole) ms")
        case .steps:             return String(localized: "\(whole.formatted(.number.locale(AppLanguage.activeLocale))) per day")
        case .exercise:
            // 7.5 MET-hours are the 150 moderate minutes of the public guideline: 20 minutes each.
            return String(localized: "\(Int((c.value * 20).rounded())) min per week, moderate equivalent")
        case .strength:          return String(localized: "\(whole) min per week")
        case .sleepDuration:
            let minutes = Int((c.value * 60).rounded())
            return String(localized: "\(minutes / 60)h \(minutes % 60)m")
        case .sleepRegularity:   return String(localized: "\(whole) out of 100")
        }
    }

    private var method: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space3) {
            Button {
                withAnimation(StrandMotion.interactive) { showMethod.toggle() }
            } label: {
                HStack {
                    Text("How is it calculated?").font(StrandFont.subhead).foregroundStyle(StrandPalette.textPrimary)
                    Spacer()
                    Image(systemName: showMethod ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(StrandPalette.textTertiary)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(LiquidPressStyle())
            if showMethod {
                Group {
                    Text("Each measurement is compared with the average adult, then turned into years using large published studies that link it to mortality. Habits that overlap are not counted twice.")
                    Text("The margin covers the uncertainty of those studies and any missing measurement. The strap cannot see smoking, blood pressure, blood tests or body composition: this is an estimate to follow over time, not a medical age.")
                }
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Ages and year counts, one decimal, in the app's language.
private enum AgeText {
    static func decimal(_ x: Double) -> String {
        x.formatted(.number.precision(.fractionLength(1)).locale(AppLanguage.activeLocale))
    }

    static func signed(_ x: Double) -> String {
        let tenths = (x * 10).rounded() / 10
        return tenths.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always(includingZero: false))
            .locale(AppLanguage.activeLocale))
    }

    /// The gap between the two ages AS PRINTED, so the three numbers on screen always add up.
    static func gap(_ result: BiologicalAgeEngine.Result) -> String {
        func tenths(_ x: Double) -> Int { Int((x * 10).rounded()) }
        let gap = tenths(result.biologicalAge) - tenths(result.chronologicalAge)
        if abs(gap) < 5 { return String(localized: "About the same as your age") }
        let years = decimal(Double(abs(gap)) / 10)
        return gap < 0 ? String(localized: "\(years) years younger than your age")
                       : String(localized: "\(years) years older than your age")
    }
}

/// Years around a centre tick: left is younger, right is older. Each half is three years.
private struct YearsBar: View {
    let years: Double

    var body: some View {
        GeometryReader { geo in
            let half = geo.size.width / 2
            let length = half * min(1, abs(years) / 3)
            ZStack(alignment: .leading) {
                Capsule().fill(StrandPalette.hairline)
                Capsule()
                    .fill(years < 0 ? StrandPalette.statusPositive : StrandPalette.statusWarning)
                    .frame(width: length)
                    .offset(x: years < 0 ? half - length : half)
                Rectangle().fill(StrandPalette.textTertiary).frame(width: 1).offset(x: half - 0.5)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Why there is no age yet, shared by the Health section and the metric detail's empty state.
func biologicalAgeNotReadyCopy(nights: Int, age: Int) -> String {
    guard BiologicalAgeEngine.ageRange.contains(Double(age)) else {
        return String(localized: "Biological Age is calculated from 18 to 100 years old.")
    }
    switch BiologicalAgeHistory.minNights - nights {
    case ...0: return String(localized: "A few more days of wear and we can show your Biological Age.")
    case 1:    return String(localized: "1 more night of wear and we can show your Biological Age.")
    case let n: return String(localized: "\(n) more nights of wear and we can show your Biological Age.")
    }
}

#if DEBUG
/// Render target for `--demo-screen biologicalage` (pair with `--demo-seed`): the section as it ships.
struct BiologicalAgeDemoScreen: View {
    var body: some View {
        ScreenScaffold(title: "Health Monitor", subtitle: "Biological Age", onRefresh: {}) {
            BiologicalAgeSection()
        }
    }
}
#endif
