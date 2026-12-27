import Foundation
import StrandAnalytics
import WhoopProtocol
import WhoopStore

/// The steps sheet's 1D chart (`HourlySteps`, `NoopStepsDayChart`), read from what the store already keeps: Apple Health's hours
/// (`appleStepHour`), the strap's step readings (`stepSample`) and, for the WHOOP 4.0's estimate, its motion
/// (`gravitySample`). Nothing new is stored, so every day those were kept for has its hours, older days included.
extension Repository {
    /// `day`'s steps hour by hour, sharing out `total`, the figure the steps page shows for that day. `estimate`: the
    /// WHOOP 4.0's estimate chip, whose hours follow the strap's motion. Whose hours a day takes follows
    /// Settings › Sources › Steps (`StepsSource`), as its total does. nil when nothing recorded the day by the hour:
    /// a day imported as one total, or one from before the iPhone's hours were kept.
    ///
    /// The strap's rides and swims (`DailyAnalysis.stepExclusionSpans`) are not read here: the day's total already
    /// leaves them out, so their hours only shape how the rest of the day is shared.
    func stepHours(day: Date, total: Int, estimate: Bool) async -> HourlySteps? {
        guard total > 0, let store = await storeHandle() else { return nil }
        let key = Self.localDayKey(day)
        // The day's own device first, then the strap in use and the strap's history, as the daily rows read them.
        let ids = [dayOwnersByDay[key], deviceId, Self.whoopSource].compactMap { $0 }
            .filter { $0 != Self.appleHealthSource }
            .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        let reads = ids.map { (id: $0, rule: StrapSteps.settings($0).plan.recipe(for: key)?.rule ?? StepRule.counter) }
        let mix: HourlySteps.Mix = switch StepsSource.current {
        case .automatic: .automatic
        case .strap: .strap
        case .phone: .phone
        }
        return await Self.readStepHours(store: store, bounds: HourlySteps.boundaries(day: day), reads: reads,
                                        total: total, estimate: estimate, mix: mix)
    }

    /// The reads behind `stepHours`, off the main actor: a strap's day is up to 86,400 readings.
    nonisolated private static func readStepHours(store: WhoopStore, bounds: [Int], reads: [(id: String, rule: StepRule)],
                                                  total: Int, estimate: Bool, mix: HourlySteps.Mix) async -> HourlySteps? {
        guard let from = bounds.first, let end = bounds.last, end > from else { return nil }
        let to = end - 1
        if estimate {
            for read in reads {
                let gravity = (try? await store.gravitySamples(deviceId: read.id, from: from, to: to, limit: 200_000)) ?? []
                guard gravity.count > 1 else { continue }
                return HourlySteps.make(total: total, bounds: bounds, strap: nil, phone: [],
                                        motion: HourlySteps.motion(gravity, bounds: bounds), mix: .strap)
            }
            return nil
        }
        var strap: [Int?]?
        if mix != .phone {
            for read in reads {
                let samples = (try? await store.stepSamples(deviceId: read.id, from: from, to: to, limit: 200_000)) ?? []
                if let ticks = HourlySteps.strapTicks(samples, bounds: bounds, rule: read.rule) {
                    strap = ticks
                    break
                }
            }
        }
        let phoneRows: [(ts: Int, steps: Int)] = mix == .strap ? []
            : (try? await store.appleStepHours(deviceId: appleHealthSource, fromTs: from, toTs: to)) ?? []
        return HourlySteps.make(total: total, bounds: bounds, strap: strap,
                                phone: HourlySteps.phoneSteps(phoneRows, bounds: bounds), mix: mix)
    }
}
