import SwiftUI
import StrandDesign
import WhoopStore

/// One exercise across every session: the line, the records, and the best set of each session.
struct LiftProgressSheet: View {
    @EnvironmentObject var repo: Repository

    @State private var exercises: [LiftProgress] = []
    @State private var selected: String?
    @State private var loaded = false

    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue
    private var unitSystem: UnitSystem { UnitSystem(rawValue: unitSystemRaw) ?? .metric }

    private var current: LiftProgress? {
        exercises.first { $0.exercise == selected } ?? exercises.first
    }

    var body: some View {
        ScreenScaffold(title: "Progress", subtitle: "Working sets only, from every session you finished.") {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionGap) {
                if !loaded {
                    ComingSoon(what: "Reading your sessions…", symbol: "chart.line.uptrend.xyaxis")
                } else if let current {
                    picker(current)
                    chart(current)
                    records(current)
                    sessions(current)
                } else {
                    NoopCard {
                        Text("Finished sessions land here, with every set you logged.")
                            .font(StrandFont.footnote)
                            .foregroundStyle(StrandPalette.textSecondary)
                    }
                }
            }
        }
        #if os(iOS)
        .presentationDragIndicator(.visible)
        #else
        .frame(width: 560, height: 780)
        #endif
        .background(StrandPalette.surfaceBase)
        .task { await load() }
    }

    private func picker(_ current: LiftProgress) -> some View {
        Menu {
            Picker("Exercise", selection: Binding(get: { current.exercise }, set: { selected = $0 })) {
                ForEach(exercises, id: \.exercise) { Text($0.exercise).tag($0.exercise) }
            }
        } label: {
            HStack(spacing: NoopMetrics.rowSpacing) {
                Text(current.exercise)
                    .font(StrandFont.headline)
                    .foregroundStyle(StrandPalette.textPrimary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down")
                    .font(StrandFont.caption)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .accessibilityHidden(true)
            }
            .padding(14)
            .background(StrandPalette.surfaceRaised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Exercise")
        .accessibilityValue(current.exercise)
    }

    // MARK: - The line

    @ViewBuilder
    private func chart(_ progress: LiftProgress) -> some View {
        let measure = progress.measure
        let points = progress.entries.compactMap { entry in
            entry.value(measure).map { TrendPoint(date: date(entry), value: display($0, measure)) }
        }
        if points.count >= 2 {
            ChartCard(title: title(measure), subtitle: String(localized: "One point per session"),
                      trailing: points.last.map { text($0.value, measure) }) {
                TrendChart(points: points, gradient: StrandPalette.effortGradient,
                           valueRange: range(points), height: NoopMetrics.chartHeight,
                           valueFormat: { text($0, measure) })
            }
        } else {
            NoopCard {
                Text("The line starts with the second session of this exercise.")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func title(_ measure: LiftProgress.Measure) -> LocalizedStringKey {
        switch measure {
        case .estimatedOneRepMax: return "Estimated 1RM"
        case .heaviestWeight: return "Heaviest set"
        case .mostReps: return "Most reps"
        }
    }

    /// Weights are plotted in the unit they are read in, so the axis is round in that unit.
    private func display(_ value: Double, _ measure: LiftProgress.Measure) -> Double {
        measure == .mostReps ? value : LiftFormat.display(fromKilograms: value, system: unitSystem)
    }

    private func text(_ value: Double, _ measure: LiftProgress.Measure) -> String {
        measure == .mostReps ? LiftFormat.trim(value.rounded())
            : "\(LiftFormat.trim((value * 10).rounded() / 10)) \(LiftFormat.weightUnit(unitSystem))"
    }

    private func range(_ points: [TrendPoint]) -> ClosedRange<Double> {
        let values = points.map(\.value)
        let low = values.min() ?? 0, high = values.max() ?? 1
        let pad = max((high - low) * 0.15, 1)
        return max(0, low - pad)...(high + pad)
    }

    // MARK: - Records

    private func records(_ progress: LiftProgress) -> some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            SectionHeader("Records", overline: "Every session")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: NoopMetrics.rowSpacing)],
                      alignment: .leading, spacing: NoopMetrics.rowSpacing) {
                if let entry = progress.record({ $0.value(.estimatedOneRepMax) }),
                   let kg = entry.value(.estimatedOneRepMax) {
                    tile("Estimated 1RM", text(display(kg, .estimatedOneRepMax), .estimatedOneRepMax), entry)
                }
                if let entry = progress.record({ $0.value(.heaviestWeight) }), let set = entry.heaviest {
                    tile("Heaviest set", setText(set), entry)
                }
                if let entry = progress.record({ $0.value(.mostReps) }), let set = entry.longest {
                    tile("Most reps", setText(set), entry)
                }
                if let entry = progress.record({ $0.summary.volumeKg }) {
                    tile("Volume", LiftFormat.weight(entry.summary.volumeKg, system: unitSystem), entry)
                }
            }
        }
    }

    private func tile(_ label: LocalizedStringKey, _ value: String, _ entry: LiftProgress.Entry) -> some View {
        NoopCard(padding: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(label).strandOverline()
                Text(value)
                    .font(StrandFont.title2)
                    .foregroundStyle(StrandPalette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(date(entry).formatted(date: .abbreviated, time: .omitted))
                    .font(StrandFont.caption)
                    .foregroundStyle(StrandPalette.textTertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Session by session

    private func sessions(_ progress: LiftProgress) -> some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            SectionHeader("Sessions", overline: "Best set")
            NoopCard {
                VStack(alignment: .leading, spacing: NoopMetrics.rowSpacing) {
                    ForEach(progress.entries.reversed(), id: \.sessionId) { entry in
                        HStack(alignment: .firstTextBaseline, spacing: NoopMetrics.gap) {
                            Text(date(entry).formatted(date: .abbreviated, time: .omitted))
                                .font(StrandFont.caption)
                                .foregroundStyle(StrandPalette.textSecondary)
                            Spacer(minLength: 0)
                            Text(bestSet(entry))
                                .font(StrandFont.bodyNumber)
                                .foregroundStyle(StrandPalette.textPrimary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    /// The set the session's figure comes from; without a weight that is the one with the most reps.
    private func bestSet(_ entry: LiftProgress.Entry) -> String {
        guard let kg = entry.summary.bestWeightKg, kg > 0, let reps = entry.summary.bestReps else {
            return entry.longest.map(setText) ?? "—"
        }
        return "\(LiftFormat.weight(kg, system: unitSystem)) × \(reps)"
    }

    private func setText(_ set: LiftSetRow) -> String {
        let reps = set.reps.map(String.init) ?? "—"
        guard let kg = set.weightKg, kg > 0 else { return String(localized: "\(reps) reps") }
        return "\(LiftFormat.weight(kg, system: unitSystem)) × \(reps)"
    }

    private func date(_ entry: LiftProgress.Entry) -> Date {
        Date(timeIntervalSince1970: TimeInterval(entry.startTs))
    }

    private func load() async {
        guard let store = await repo.storeHandle() else { return }
        let finished = ((try? await store.liftSessions(deviceId: repo.deviceId, fromTs: 0,
                                                       toTs: Int(Date().timeIntervalSince1970))) ?? [])
            .filter { $0.endTs != nil }
        var logged: [(session: LiftSessionRow, sets: [LiftSetRow])] = []
        for session in finished {
            logged.append((session, (try? await store.liftSets(sessionId: session.id)) ?? []))
        }
        exercises = LiftProgress.byExercise(logged)
        loaded = true
    }
}
