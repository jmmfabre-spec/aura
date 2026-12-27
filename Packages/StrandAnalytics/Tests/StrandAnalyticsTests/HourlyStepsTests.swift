import XCTest
import WhoopProtocol
@testable import StrandAnalytics

final class HourlyStepsTests: XCTestCase {
    private func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    /// 27 Dec 2026, 00:00 UTC.
    private let midnight = 1_798_329_600
    private var day: [Int] {
        HourlySteps.boundaries(day: Date(timeIntervalSince1970: TimeInterval(midnight + 3_600)), calendar: calendar("UTC"))
    }

    /// One reading a second from `from` to `to`, the counter rising `perSecond` in each second of `walking`, labelled
    /// walk there and still elsewhere. The counter starts near its wrap.
    private func strap(from: Int, to: Int, walking: [ClosedRange<Int>], perSecond: Int = 2) -> [StepSample] {
        var counter = 65_400
        return (from...to).map { ts in
            let moving = walking.contains { $0.contains(ts) } && ts != from
            if moving { counter = (counter + perSecond) & 0xFFFF }
            return StepSample(ts: ts, counter: counter, activityClass: moving ? 1 : 0)
        }
    }

    // MARK: The day's hours

    func testAnOrdinaryDayHasTwentyFourHours() {
        let bounds = day
        XCTAssertEqual(bounds.count, 25)
        XCTAssertEqual(bounds.first, midnight)
        XCTAssertEqual(bounds.last, midnight + 86_400)
    }

    func testTheDaysTheClockChangesHaveTwentyThreeAndTwentyFiveHours() {
        let paris = calendar("Europe/Paris")
        let spring = DateComponents(calendar: paris, timeZone: paris.timeZone, year: 2026, month: 3, day: 29, hour: 12).date!
        let autumn = DateComponents(calendar: paris, timeZone: paris.timeZone, year: 2026, month: 10, day: 25, hour: 12).date!
        XCTAssertEqual(HourlySteps.boundaries(day: spring, calendar: paris).count, 24)
        XCTAssertEqual(HourlySteps.boundaries(day: autumn, calendar: paris).count, 26)
    }

    func testAReadingFallsInItsOwnHour() {
        XCTAssertEqual(HourlySteps.index(of: midnight, in: day), 0)
        XCTAssertEqual(HourlySteps.index(of: midnight + 3_599, in: day), 0)
        XCTAssertEqual(HourlySteps.index(of: midnight + 3_600, in: day), 1)
        XCTAssertEqual(HourlySteps.index(of: midnight + 86_399, in: day), 23)
        XCTAssertNil(HourlySteps.index(of: midnight - 1, in: day))
        XCTAssertNil(HourlySteps.index(of: midnight + 86_400, in: day))
    }

    // MARK: Sharing out

    func testTheShareAddsUpToTheAmountExactly() {
        let parts = HourlySteps.share(10_001, by: [1, 1, 1, 0, 2.5])
        XCTAssertEqual(parts?.reduce(0, +), 10_001)
        XCTAssertEqual(parts?[3], 0)
        XCTAssertEqual(parts, [1_819, 1_818, 1_818, 0, 4_546])
    }

    func testARoundingTieGoesToTheEarlierHour() {
        XCTAssertEqual(HourlySteps.share(1, by: [1, 1]), [1, 0])
        XCTAssertEqual(HourlySteps.share(5, by: [1, 1]), [3, 2])
    }

    func testNothingToShareByGivesNoHours() {
        XCTAssertNil(HourlySteps.share(500, by: [0, 0, .nan]))
        XCTAssertNil(HourlySteps.share(500, by: []))
    }

    // MARK: The strap

    func testTheStrapsTicksLandInTheHourTheyWereWalked() throws {
        // 08:10–08:20, then a walk across 09:00 from 08:55 to 09:05.
        let h8 = midnight + 8 * 3_600
        let samples = strap(from: h8, to: h8 + 3_900, walking: [h8 + 600...h8 + 1_200, h8 + 3_300...h8 + 3_900])
        let hours = try XCTUnwrap(HourlySteps.strapTicks(samples, bounds: day))
        XCTAssertEqual(hours[8], 2 * 601 + 2 * 300)
        XCTAssertEqual(hours[9], 2 * 301)
        XCTAssertNil(hours[7], "the strap sent nothing before 08:00")
        XCTAssertNil(hours[10])
        XCTAssertEqual(hours.compactMap { $0 }.reduce(0, +), StepsCounter.stepsInWindow(samples))
    }

    func testAnHourTheStrapWasWornButStillIsRecordedWithNoTicks() throws {
        let h3 = midnight + 3 * 3_600
        let hours = try XCTUnwrap(HourlySteps.strapTicks(strap(from: h3, to: h3 + 600, walking: []), bounds: day))
        XCTAssertEqual(hours[3], 0)
    }

    func testTheWalkRuleKeepsWalksAndDropsArmMovement() throws {
        let h8 = midnight + 8 * 3_600
        // A ten-minute walk across 09:00, and a short burst of arm movement at 14:00.
        var samples = strap(from: h8, to: h8 + 3_900, walking: [h8 + 3_300...h8 + 3_900])
        let h14 = midnight + 14 * 3_600
        samples += strap(from: h14, to: h14 + 60, walking: [h14 + 10...h14 + 13])
        let walks = try XCTUnwrap(HourlySteps.strapTicks(samples, bounds: day, rule: .walks))
        let counter = try XCTUnwrap(HourlySteps.strapTicks(samples, bounds: day, rule: .counter))
        XCTAssertEqual(walks[8], 2 * 300)
        XCTAssertEqual(walks[9], 2 * 301)
        XCTAssertEqual(walks[14], 0, "eight ticks of arm movement are not a walk")
        XCTAssertEqual(counter[14], 8)
        XCTAssertEqual(walks.compactMap { $0 }.reduce(0, +), StepsCounter.stepsInWindow(samples, rule: .walks))
    }

    func testARideIsLeftOutOfItsHour() throws {
        let h8 = midnight + 8 * 3_600
        let samples = strap(from: h8, to: h8 + 1_200, walking: [h8...h8 + 1_200])
        let hours = try XCTUnwrap(HourlySteps.strapTicks(samples, bounds: day, excluding: [h8 + 600..<h8 + 1_201]))
        XCTAssertEqual(hours[8], 2 * 599)
    }

    func testOneReadingIsNotAnHourOfTicks() {
        XCTAssertNil(HourlySteps.strapTicks([StepSample(ts: midnight, counter: 3)], bounds: day))
    }

    // MARK: The phone and the 4.0

    func testThePhonesHoursAreKeptByTheirStart() {
        let phone = HourlySteps.phoneSteps([(ts: midnight + 7 * 3_600, steps: 900), (ts: midnight + 12 * 3_600, steps: 3_100),
                                            (ts: midnight - 3_600, steps: 5_000)], bounds: day)
        XCTAssertEqual(phone.count, 24)
        XCTAssertEqual(phone[7], 900)
        XCTAssertEqual(phone[12], 3_100)
        XCTAssertNil(phone[8])
    }

    func testTheFourPointOhsMotionAddsUpToItsDay() {
        let h10 = midnight + 10 * 3_600
        let gravity = (0..<200).map { i in
            GravitySample(ts: h10 + 3_000 + i * 6, x: i % 2 == 0 ? 0.1 : -0.2, y: 0.9, z: Double(i % 3) * 0.05)
        }
        let hours = HourlySteps.motion(gravity, bounds: day)
        XCTAssertGreaterThan(hours[10], 0)
        XCTAssertGreaterThan(hours[11], 0)
        XCTAssertEqual(hours.reduce(0, +), StepsEstimateEngine.dayMotionIntensity(gravity), accuracy: 1e-9)
    }

    // MARK: The day

    func testAutomaticKeepsThePhonesCountInTheHoursTheStrapMissed() throws {
        var strap = [Int?](repeating: nil, count: 24)
        strap[8] = 1_000; strap[9] = 3_000; strap[13] = 0
        var phone = [Int?](repeating: nil, count: 24)
        phone[8] = 900; phone[17] = 1_200; phone[13] = 400
        // The day's 6,000: the strap's 4,800 after its own correction, and the phone's 1,200 at 17:00.
        let hours = try XCTUnwrap(HourlySteps.make(total: 6_000, bounds: day, strap: strap, phone: phone, mix: .automatic))
        XCTAssertEqual(hours.origin, .strapAndPhone)
        XCTAssertEqual(hours.total, 6_000)
        XCTAssertEqual(hours.hours[17].steps, 1_200)
        XCTAssertTrue(hours.hours[17].fromPhone)
        XCTAssertEqual(hours.hours[8].steps, 1_200)
        XCTAssertEqual(hours.hours[9].steps, 3_600)
        XCTAssertEqual(hours.hours[13].steps, 0, "an hour the strap was worn in is the strap's, even when still")
        XCTAssertFalse(hours.hours[8].fromPhone)
        XCTAssertTrue(hours.hasPhoneHours)
    }

    func testAutomaticWithEveryHourTheStrapsIsTheStrapsShape() throws {
        var strap = [Int?](repeating: nil, count: 24)
        strap[8] = 1_000; strap[9] = 3_000
        let hours = try XCTUnwrap(HourlySteps.make(total: 5_000, bounds: day, strap: strap, phone: [], mix: .automatic))
        XCTAssertEqual(hours.origin, .strap)
        XCTAssertEqual(hours.hours[8].steps, 1_250)
        XCTAssertEqual(hours.hours[9].steps, 3_750)
        XCTAssertFalse(hours.hasPhoneHours)
    }

    func testADayTheStrapCountedNothingTakesThePhonesHours() throws {
        var phone = [Int?](repeating: nil, count: 24)
        phone[10] = 2_000; phone[18] = 500
        for mix in [HourlySteps.Mix.automatic, .phone] {
            let hours = try XCTUnwrap(HourlySteps.make(total: 2_500, bounds: day, strap: nil, phone: phone, mix: mix))
            XCTAssertEqual(hours.origin, .phone)
            XCTAssertEqual(hours.hours[10].steps, 2_000)
            XCTAssertEqual(hours.hours[18].steps, 500)
        }
    }

    func testThePhoneMixNeverTakesTheStrap() {
        var strap = [Int?](repeating: nil, count: 24)
        strap[8] = 1_000
        XCTAssertNil(HourlySteps.make(total: 2_500, bounds: day, strap: strap, phone: [], mix: .phone))
    }

    func testTheEstimateFollowsTheMotion() throws {
        var motion = [Double](repeating: 0, count: 24)
        motion[7] = 1; motion[19] = 3
        let hours = try XCTUnwrap(HourlySteps.make(total: 4_000, bounds: day, strap: nil, phone: [], motion: motion, mix: .strap))
        XCTAssertEqual(hours.origin, .motion)
        XCTAssertEqual(hours.hours[7].steps, 1_000)
        XCTAssertEqual(hours.hours[19].steps, 3_000)
    }

    func testNoTotalOrNoHoursGivesNoBreakdown() {
        var phone = [Int?](repeating: nil, count: 24)
        phone[10] = 2_000
        XCTAssertNil(HourlySteps.make(total: 0, bounds: day, strap: nil, phone: phone, mix: .automatic))
        XCTAssertNil(HourlySteps.make(total: 3_000, bounds: day, strap: nil, phone: [], mix: .automatic))
    }

    func testThePeakTheActiveHoursAndTheHalfway() {
        let steps = [0, 0, 0, 0, 0, 0, 0, 300, 1_200, 100, 0, 0, 2_000, 0, 0, 0, 0, 2_000, 249, 250, 0, 0, 0, 0]
        let hours = HourlySteps(hours: steps.enumerated().map { HourlySteps.Hour(start: midnight + $0.offset * 3_600, steps: $0.element) },
                                origin: .phone)
        XCTAssertEqual(hours.total, 6_099)
        XCTAssertEqual(hours.peak?.start, midnight + 12 * 3_600, "the earlier of two equal hours")
        XCTAssertEqual(hours.activeHours, 5)
        XCTAssertEqual(hours.halfBy?.start, midnight + 12 * 3_600)
        let still = HourlySteps(hours: [HourlySteps.Hour(start: midnight, steps: 0)], origin: .phone)
        XCTAssertNil(still.peak)
        XCTAssertNil(still.halfBy)
    }
}
