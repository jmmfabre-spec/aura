import SwiftUI
import Charts
import StrandAnalytics

/// The steps sheet's chart on its 1D period: the day, hour by hour (`HourlySteps`), in the place of the daily chart.
/// The bars add up to the figure above them, the busiest hour is drawn in full, and an hour the iPhone filled in for
/// the strap is drawn lighter. Under the bars: the busiest hour, the active hours and when the day reached half its
/// steps.
struct NoopStepsDayChart: View {
    /// The day the 1D period shows, and its figure (0 when it has none).
    let day: Date
    let total: Int
    /// The WHOOP 4.0's estimate chip, whose hours follow the strap's motion.
    let estimate: Bool
    let tint: Color
    @Environment(Repository.self) private var repo
    @State private var hours: HourlySteps?
    /// The day whose hours have been read, so "no record" is never said while they load.
    @State private var loaded: String?

    /// The daily chart's height on the sheet, so the page keeps its shape when the period changes.
    static let height: CGFloat = 320

    private var key: String { "\(Repository.localDayKey(day))|\(total)|\(estimate)|\(repo.refreshSeq)" }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.m) {
            if let hours, loaded == key {
                chart(hours)
                figures(hours)
                Text(Self.origin(hours) + (hours.hasPhoneHours
                    ? " " + String(localized: "Lighter bars are your iPhone's count, in hours your strap recorded nothing.")
                    : ""))
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)
            } else if loaded == key {
                Text(total > 0 ? String(localized: "No hour-by-hour record for this day.")
                               : String(localized: "No readings in this period"))
                    .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.inkSoft)
                    .frame(maxWidth: .infinity, minHeight: Self.height)
            } else {
                // The chart keeps its height while the hours load, so the cards below do not jump.
                Color.clear.frame(height: Self.height)
            }
        }
        .task(id: key) {
            let key = key
            let read = total > 0 ? await repo.stepHours(day: day, total: total, estimate: estimate) : nil
            guard !Task.isCancelled else { return }
            hours = read
            loaded = key
        }
    }

    private func chart(_ hours: HourlySteps) -> some View {
        let peak = hours.peak?.start
        let dates = hours.hours.map { Self.date($0.start) }
        let end = Self.date((hours.hours.last?.start ?? 0) + 3_600)
        return Chart(hours.hours, id: \.start) { hour in
            BarMark(x: .value("Hour", Self.date(hour.start), unit: .hour), y: .value("Steps", hour.steps))
                .foregroundStyle(tint.opacity(hour.start == peak ? 1 : hour.fromPhone ? 0.3 : 0.6))
                .cornerRadius(2)
        }
        .chartXScale(domain: (dates.first ?? end)...end)
        .chartXAxis {
            // The daily chart's own axes: quiet labels, the clock every six hours.
            AxisMarks(values: .stride(by: .hour, count: 6)) { value in
                AxisValueLabel { Text(value.as(Date.self).map(Self.clock) ?? "") }
                    .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopQuietInk())
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(Color.white.opacity(0.06))
                AxisValueLabel { Text(value.as(Int.self).map(Self.count) ?? "") }
                    .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopQuietInk(.muted))
            }
        }
        .noopChart(x: Date.self, snap: dates, zoom: false) { date in
            guard let hour = hours.hours.first(where: { Self.date($0.start) == date }) else { return nil }
            return NoopChartReadout(value: String(localized: "\(Self.count(hour.steps)) steps"), detail: Self.span(hour.start),
                                    y: Double(hour.steps), tint: tint)
        }
        .noopChartVoice(String(localized: "Steps by hour")) {
            NoopChartVoice(title: String(localized: "Steps by hour"),
                           points: hours.hours.map { (x: Double($0.start), y: Double($0.steps)) },
                           value: { String(localized: "\(Self.count(Int($0.rounded()))) steps") },
                           place: { Self.span(Int($0)) })
        }
        .frame(height: Self.height - 80)
        .padding(.top, NoopSpace.xs)
    }

    private func figures(_ hours: HourlySteps) -> some View {
        HStack(alignment: .top, spacing: NoopSpace.m) {
            if let peak = hours.peak {
                figure(Self.clock(Self.date(peak.start)),
                       String(localized: "busiest hour, \(Self.count(peak.steps)) steps"))
            }
            figure("\(hours.activeHours)", String(localized: "hours with \(Self.count(HourlySteps.activeHourSteps)) steps or more"))
            if let half = hours.halfBy {
                figure(Self.clock(Self.date(half.start + 3_600)), String(localized: "half your steps done by"))
            }
        }
    }

    private func figure(_ value: String, _ caption: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(NoopHTMLFont.outfit(NoopType.title3, weight: .medium)).monospacedDigit().foregroundStyle(tint)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(caption).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// Where the hours' shape came from, under the bars.
    private static func origin(_ hours: HourlySteps) -> String {
        switch hours.origin {
        case .strap: String(localized: "From your strap's step counter.")
        case .phone: String(localized: "From your iPhone's count, hour by hour.")
        case .strapAndPhone: String(localized: "From your strap, and your iPhone for the hours it missed.")
        case .motion: String(localized: "From your strap's movement, as the estimate is.")
        }
    }

    private static func date(_ ts: Int) -> Date { Date(timeIntervalSince1970: TimeInterval(ts)) }

    private static func clock(_ date: Date) -> String { AppClock.hourMinuteFormatter().string(from: date) }

    /// "14:00–15:00", in the wearer's clock.
    private static func span(_ start: Int) -> String { "\(clock(date(start)))–\(clock(date(start + 3_600)))" }

    private static func count(_ n: Int) -> String { n.formatted(.number.locale(AppLanguage.activeLocale)) }
}
