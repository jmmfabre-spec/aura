import Foundation
import WhoopProtocol

/// A day's steps hour by hour, for the steps page's By hour card.
///
/// The day keeps the total the page shows; the hours only share it out. Apple Health's hours (`appleStepHour`) are
/// counts of their own, so an hour the phone filled in for the strap keeps its count as it is. The strap's ticks and
/// the WHOOP 4.0's motion are a shape: they are scaled so the hours add up to the day's total (`share`). A correction,
/// the walk rule or a strap's locked day moves the day's number, and the bars follow it without this file knowing
/// how each one was counted.
///
/// Nothing new is stored: the phone's hours are already kept, and the strap's readings are kept second by second.
public struct HourlySteps: Equatable, Sendable {
    /// Where the hours' shape came from.
    public enum Origin: String, Equatable, Sendable {
        /// The strap's own step counter (a WHOOP 5.0 or MG, or another wearable that sends one).
        case strap
        /// Apple Health's hourly counts.
        case phone
        /// The strap's counter, with the phone's count in the hours the strap recorded nothing.
        case strapAndPhone
        /// The WHOOP 4.0's motion, which its estimate is made from.
        case motion
    }

    /// Whose hours a day takes, as `StepsSource` decides for the day's total.
    public enum Mix: Sendable {
        /// The strap's, with the phone's in the hours the strap recorded nothing.
        case automatic
        /// The strap's only.
        case strap
        /// Apple Health's only.
        case phone
    }

    public struct Hour: Equatable, Sendable {
        /// Unix seconds of the hour's start.
        public let start: Int
        public let steps: Int
        /// The phone counted this hour because the strap recorded nothing in it.
        public let fromPhone: Bool

        public init(start: Int, steps: Int, fromPhone: Bool = false) {
            self.start = start; self.steps = steps; self.fromPhone = fromPhone
        }
    }

    public let hours: [Hour]
    public let origin: Origin

    public init(hours: [Hour], origin: Origin) {
        self.hours = hours; self.origin = origin
    }

    /// An hour with this many steps counts as active: about two and a half minutes of walking, the hourly nudge
    /// other trackers use.
    public static let activeHourSteps = 250

    public var total: Int { hours.reduce(0) { $0 + $1.steps } }

    /// The hour with the most steps; the earlier one on a tie. nil when no hour has any.
    public var peak: Hour? {
        var best: Hour?
        for hour in hours where hour.steps > (best?.steps ?? 0) { best = hour }
        return best
    }

    /// How many hours reached `activeHourSteps`.
    public var activeHours: Int { hours.filter { $0.steps >= Self.activeHourSteps }.count }

    /// The hour in which the day reached half its steps. nil when it has none.
    public var halfBy: Hour? {
        let half = (total + 1) / 2
        guard half > 0 else { return nil }
        var running = 0
        for hour in hours {
            running += hour.steps
            if running >= half { return hour }
        }
        return hours.last
    }

    /// Some of the hours are the phone's count.
    public var hasPhoneHours: Bool { hours.contains(where: \.fromPhone) }

    // MARK: - The day's hours

    /// The starts of the local day's hours and then its end, the next midnight: 25 values on most days, 24 or 26 on
    /// the day the clock changes. Empty when the calendar cannot find the next day.
    public static func boundaries(day: Date, calendar: Calendar = .current) -> [Int] {
        let start = calendar.startOfDay(for: day)
        guard let next = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        let end = Int(next.timeIntervalSince1970)
        var out = [Int(start.timeIntervalSince1970)]
        while let last = out.last, last + 3_600 < end { out.append(last + 3_600) }
        out.append(end)
        return out
    }

    /// The hour `ts` falls in, or nil outside the day.
    static func index(of ts: Int, in bounds: [Int]) -> Int? {
        guard bounds.count > 1, let first = bounds.first, let end = bounds.last, ts >= first, ts < end else { return nil }
        return min((ts - first) / 3_600, bounds.count - 2)
    }

    // MARK: - Each source by the hour

    /// The strap's ticks in each hour, from the increments `StepsCounter.stepsInWindow` keeps for the day: each one
    /// in the hour of the later reading, as the daily count judges it. An hour the strap sent nothing in is nil;
    /// the whole result is nil with fewer than two readings.
    public static func strapTicks(_ samples: [StepSample], bounds: [Int], rule: StepRule = .counter,
                                  excluding windows: [Range<Int>] = []) -> [Int?]? {
        let sorted = samples.sorted { $0.ts < $1.ts }
        guard sorted.count >= 2, bounds.count > 1 else { return nil }
        var out = [Int?](repeating: nil, count: bounds.count - 1)
        for sample in sorted {
            if let h = index(of: sample.ts, in: bounds), out[h] == nil { out[h] = 0 }
        }
        let classed = StepsCounter.hasActivityClasses(sorted)
        if rule == .walks, classed {
            var walks = HourlyWalks()
            for i in 1..<sorted.count where !StepsCounter.isExcluded(sorted[i].ts, by: windows) {
                walks.add(sorted[i - 1], sorted[i])
            }
            for (ts, ticks) in walks.finish() {
                if let h = index(of: ts, in: bounds) { out[h] = (out[h] ?? 0) + ticks }
            }
            return out
        }
        for i in 1..<sorted.count {
            let delta = (sorted[i].counter - sorted[i - 1].counter) & 0xFFFF
            guard StepsCounter.shouldCountDelta(activityClass: sorted[i].activityClass, hasActivityClasses: classed),
                  !StepsCounter.isExcluded(sorted[i].ts, by: windows),
                  StepsCounter.isPlausibleDelta(previousTs: sorted[i - 1].ts, currentTs: sorted[i].ts, delta: delta),
                  let h = index(of: sorted[i].ts, in: bounds) else { continue }
            out[h] = (out[h] ?? 0) + delta
        }
        return out
    }

    /// Apple Health's count in each hour; nil for an hour it has no row for.
    public static func phoneSteps(_ rows: [(ts: Int, steps: Int)], bounds: [Int]) -> [Int?] {
        var out = [Int?](repeating: nil, count: max(0, bounds.count - 1))
        for row in rows {
            if let h = index(of: row.ts, in: bounds) { out[h] = (out[h] ?? 0) + max(0, row.steps) }
        }
        return out
    }

    /// The WHOOP 4.0's motion in each hour, the same sum `StepsEstimateEngine.dayMotionIntensity` makes for the day,
    /// with each move in the hour of the later reading.
    public static func motion(_ gravity: [GravitySample], bounds: [Int]) -> [Double] {
        var out = [Double](repeating: 0, count: max(0, bounds.count - 1))
        let sorted = gravity.sorted { $0.ts < $1.ts }
        guard sorted.count > 1 else { return out }
        for i in 1..<sorted.count {
            guard let h = index(of: sorted[i].ts, in: bounds) else { continue }
            let a = sorted[i - 1], b = sorted[i]
            let dx = a.x - b.x, dy = a.y - b.y, dz = a.z - b.z
            out[h] += (dx * dx + dy * dy + dz * dz).squareRoot()
        }
        return out
    }

    // MARK: - Sharing out the day

    /// The day's hours, sharing out `total`: the number the steps page shows for the day. `strap` and `phone` come
    /// from `strapTicks` and `phoneSteps`, `motion` from `motion`. nil when no source recorded anything by the hour.
    public static func make(total: Int, bounds: [Int], strap: [Int?]?, phone: [Int?], motion: [Double]? = nil,
                            mix: Mix) -> HourlySteps? {
        guard total > 0, bounds.count > 1 else { return nil }
        let count = bounds.count - 1
        let starts = Array(bounds.prefix(count))
        func fit<T>(_ values: [T]?, _ empty: T) -> [T]? {
            guard let values else { return nil }
            return Array(values.prefix(count)) + Array(repeating: empty, count: max(0, count - values.count))
        }
        let strap = fit(strap, nil), phone = fit(phone, nil) ?? [], motion = fit(motion, 0)
        let strapShape = strap?.map { Double($0 ?? 0) }
        let phoneShape = phone.map { Double($0 ?? 0) }

        func shared(_ shape: [Double]?, _ origin: Origin) -> HourlySteps? {
            guard let shape, let parts = share(total, by: shape) else { return nil }
            return HourlySteps(hours: (0..<count).map { Hour(start: starts[$0], steps: parts[$0]) }, origin: origin)
        }

        switch mix {
        case .phone:
            return shared(phoneShape, .phone)
        case .strap:
            return shared(strapShape, .strap) ?? shared(motion, .motion)
        case .automatic:
            if let strap, let strapShape, strapShape.contains(where: { $0 > 0 }) {
                // The phone's count in the hours the strap sent nothing, as `StepsSource.apply` adds them to the day.
                let gaps = (0..<count).map { strap[$0] == nil ? (phone[$0] ?? 0) : 0 }
                let gapSum = gaps.reduce(0, +)
                if gapSum == 0 { return shared(strapShape, .strap) }
                if gapSum < total, let parts = share(total - gapSum, by: strapShape) {
                    return HourlySteps(hours: (0..<count).map {
                        Hour(start: starts[$0], steps: parts[$0] + gaps[$0], fromPhone: gaps[$0] > 0)
                    }, origin: .strapAndPhone)
                }
            }
            // A day the strap counted nothing takes the phone's count; a 4.0 with no phone counts its motion.
            return shared(phoneShape, .phone) ?? shared(strapShape, .strap) ?? shared(motion, .motion)
        }
    }

    /// `amount` shared out in proportion to `shape`, in whole steps that add up to it exactly. The steps the rounding
    /// leaves over go to the hours that lost most to it, the earlier hour first on a tie. nil when the shape holds
    /// nothing above zero.
    public static func share(_ amount: Int, by shape: [Double]) -> [Int]? {
        let weights = shape.map { $0.isFinite ? max(0, $0) : 0 }
        let sum = weights.reduce(0, +)
        guard amount >= 0, sum > 0 else { return nil }
        let exact = weights.map { Double(amount) * $0 / sum }
        var parts = exact.map { Int($0.rounded(.down)) }
        let order = exact.indices.sorted { a, b in
            let ra = exact[a] - Double(parts[a]), rb = exact[b] - Double(parts[b])
            return ra != rb ? ra > rb : a < b
        }
        var left = amount - parts.reduce(0, +)
        var next = 0
        while left > 0, !order.isEmpty {
            parts[order[next % order.count]] += 1
            left -= 1; next += 1
        }
        // Floating point can round one hour up past the amount; take it back from the largest.
        while left < 0, let largest = parts.indices.max(by: { parts[$0] < parts[$1] }), parts[largest] > 0 {
            parts[largest] -= 1
            left += 1
        }
        return parts
    }
}

/// `WalkCounter` with each kept tick left at the second it came, so a walk across the hour is split where it was
/// walked. Its rules are `WalkCounter`'s; outside a night its kept ticks add up to the same total.
struct HourlyWalks {
    private var kept: [Int: Int] = [:]
    private var run: [(ts: Int, ticks: Int)] = [], stretch: [(ts: Int, ticks: Int)] = []
    private var stretchRuns: [(ts: Int, ticks: Int)] = []
    private var runTicks = 0, stretchTicks = 0
    private var stretchStart = 0, last: Int?

    mutating func add(_ prior: StepSample, _ current: StepSample) {
        let delta = (current.counter - prior.counter) & 0xFFFF
        let elapsed = current.ts - prior.ts
        guard elapsed > 0, delta >= 1, delta < StepsCounter.maxStepDelta,
              delta <= max(WalkCounter.maxCatchUp, elapsed * StepsCounter.maxTicksPerSecond) else { return }
        if let last {
            if current.ts - last > WalkCounter.runGap { closeRun() }
            if current.ts - last > WalkCounter.stretchGap { closeStretch() }
        }
        if last == nil { stretchStart = current.ts }
        last = current.ts
        run.append((ts: current.ts, ticks: delta)); runTicks += delta
        stretch.append((ts: current.ts, ticks: delta)); stretchTicks += delta
    }

    private mutating func closeRun() {
        if runTicks >= WalkCounter.runSteps { stretchRuns += run }
        run = []; runTicks = 0
    }

    private mutating func closeStretch() {
        guard let end = last else { return }
        let whole = stretchTicks >= WalkCounter.stretchSteps && end - stretchStart >= WalkCounter.stretchSeconds
        for tick in whole ? stretch : stretchRuns { kept[tick.ts, default: 0] += tick.ticks }
        stretch = []; stretchRuns = []; stretchTicks = 0
        last = nil
    }

    /// The kept ticks by the second they came.
    mutating func finish() -> [Int: Int] {
        closeRun(); closeStretch()
        return kept
    }
}
