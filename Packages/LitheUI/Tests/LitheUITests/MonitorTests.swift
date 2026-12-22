import XCTest
@testable import LitheUI

final class MonitorKeyTests: XCTestCase {

    func testReadsTheSystemDefinedEvent() {
        // Volume up, key down: 0x00 << 16 | 0x0A << 8.
        XCTAssertEqual(MonitorKey.Press(data1: 0x0000_0A00), .init(key: .volumeUp, isDown: true))
        XCTAssertEqual(MonitorKey.Press(data1: 0x0001_0B00), .init(key: .volumeDown, isDown: false))
        XCTAssertEqual(MonitorKey.Press(data1: 0x0002_0A01), .init(key: .brightnessUp, isDown: true, isRepeat: true))
        XCTAssertEqual(MonitorKey.Press(data1: 0x0007_0A00), .init(key: .mute, isDown: true))
        XCTAssertNil(MonitorKey.Press(data1: 0x0010_0A00), "play/pause is not ours")
    }

    func testReadsOrdinaryBrightnessKeys() {
        XCTAssertEqual(MonitorKey.Press(keyCode: 144, isDown: true)?.key, .brightnessUp)
        XCTAssertEqual(MonitorKey.Press(keyCode: 145, isDown: true)?.key, .brightnessDown)
        XCTAssertNil(MonitorKey.Press(keyCode: 0, isDown: true))
    }

    func testStepsHalveWithTheModifiers() {
        XCTAssertEqual(MonitorKey.step(shift: false, option: false, control: false, command: false), 6.25)
        XCTAssertEqual(MonitorKey.step(shift: true, option: false, control: false, command: false), 3.125)
        XCTAssertEqual(MonitorKey.step(shift: true, option: true, control: false, command: false), 1.5625)
        XCTAssertNil(MonitorKey.step(shift: false, option: true, control: false, command: false), "opens System Settings")
        XCTAssertNil(MonitorKey.step(shift: false, option: false, control: true, command: false))
    }

    func testOnlyAnExternalDisplayUnderThePointerTakesBrightness() {
        let routing = MonitorKey.Routing(displays: [
            .init(uuid: "built-in", frame: CGRect(x: 0, y: 0, width: 1512, height: 982), takesBrightness: false),
            .init(uuid: "monitor", frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440), takesBrightness: true),
        ])
        XCTAssertNil(routing.target(of: .brightnessUp, at: CGPoint(x: 100, y: 100)))
        XCTAssertEqual(routing.target(of: .brightnessUp, at: CGPoint(x: 2000, y: 100)), "monitor")
        XCTAssertNil(routing.target(of: .brightnessUp, at: CGPoint(x: 9000, y: 100)))
    }

    /// Volume follows the speakers, not the pointer: AirPods stay the system's
    /// wherever the pointer is.
    func testVolumeFollowsTheOutput() {
        var routing = MonitorKey.Routing(displays: [
            .init(uuid: "monitor", frame: CGRect(x: 0, y: 0, width: 100, height: 100), takesBrightness: true),
        ])
        XCTAssertNil(routing.target(of: .volumeUp, at: CGPoint(x: 5, y: 5)))
        routing.volumeDisplay = "monitor"
        XCTAssertEqual(routing.target(of: .mute, at: CGPoint(x: -50, y: 5)), "monitor")
    }
}

final class MonitorKeyHoldTests: XCTestCase {

    private let down = MonitorKey.Press(key: .brightnessUp, isDown: true)
    private let again = MonitorKey.Press(key: .brightnessUp, isDown: true, isRepeat: true)
    private let up = MonitorKey.Press(key: .brightnessUp, isDown: false)

    func testAPressTheSystemGotStaysTheSystems() {
        var hold = MonitorKey.Hold()
        XCTAssertEqual(hold.decide(down, target: nil, step: 6.25), .pass)
        XCTAssertEqual(hold.decide(again, target: "monitor", step: 6.25), .pass, "the pointer crossed over meanwhile")
        XCTAssertEqual(hold.decide(up, target: "monitor", step: 6.25), .pass)
    }

    func testAPressLitheTookStaysLithes() {
        var hold = MonitorKey.Hold()
        XCTAssertEqual(hold.decide(down, target: "monitor", step: 6.25), .act(uuid: "monitor", step: 6.25))
        XCTAssertEqual(hold.decide(again, target: "monitor", step: 6.25), .act(uuid: "monitor", step: 6.25))
        XCTAssertEqual(hold.decide(again, target: nil, step: 6.25), .swallow)
        XCTAssertEqual(hold.decide(again, target: "monitor", step: nil), .swallow)
        XCTAssertEqual(hold.decide(up, target: nil, step: nil), .swallow)
        XCTAssertEqual(hold.decide(up, target: nil, step: nil), .pass, "one release per press")
    }

    func testANewPressDecidesAnewAfterALostRelease() {
        var hold = MonitorKey.Hold()
        _ = hold.decide(down, target: "monitor", step: 6.25)
        XCTAssertEqual(hold.decide(down, target: nil, step: 6.25), .pass)
        XCTAssertEqual(hold.decide(up, target: nil, step: 6.25), .pass)
    }

    func testAHeldMuteKeyMutesOnce() {
        var hold = MonitorKey.Hold()
        XCTAssertEqual(hold.decide(.init(key: .mute, isDown: true), target: "m", step: 6.25), .act(uuid: "m", step: 6.25))
        XCTAssertEqual(hold.decide(.init(key: .mute, isDown: true, isRepeat: true), target: "m", step: 6.25), .swallow)
    }

    func testAResetForgetsWhatWasHeld() {
        var hold = MonitorKey.Hold()
        _ = hold.decide(down, target: "monitor", step: 6.25)
        hold.reset()
        XCTAssertEqual(hold.decide(up, target: "monitor", step: 6.25), .pass)
    }
}

final class DisplayPortTests: XCTestCase {

    private let soc = "IOService:/AppleARMPE/arm-io@10F00000/AppleSoCIO/"

    func testADisplayAndItsEndpointShareAName() {
        XCTAssertEqual(DisplayPort.name(in: soc + "dispext0@B0000000/IOMobileFramebufferShim"), "dispext0")
        XCTAssertEqual(DisplayPort.name(in: soc + "dcpext0@B2E00000/AppleASCWrapV6/iop-dcpext0-nub/RTBuddy(DCPEXT0)/DCPEXT0Endpoint11/AFKDCPEXT0Endpoint11/AFKEPInterfaceServiceKextV2/dispext0:dcpav-service-epic:0/DCPAVServiceProxy"), "dispext0")
    }

    func testEndpointsNamedOnlyByTheirCoprocessor() {
        XCTAssertEqual(DisplayPort.name(in: soc + "dcpext1@1/AppleASCWrapV4/DCPAVServiceProxy"), "dispext1")
        XCTAssertEqual(DisplayPort.name(in: soc + "dcpext@1/AppleASCWrapV4/DCPAVServiceProxy"), "dispext0")
        XCTAssertEqual(DisplayPort.name(in: soc + "dcp@1/AppleASCWrapV4/DCPAVServiceProxy"), "disp0")
    }

    func testNothingToGoBy() {
        XCTAssertNil(DisplayPort.name(in: ""))
        XCTAssertNil(DisplayPort.name(in: "IOService:/AppleARMPE/display@1/Thing"))
    }
}

final class SpeakerTests: XCTestCase {

    private let two = [(uuid: "A", name: "MAG 274QF"), (uuid: "B", name: "DELL U2723QE")]

    private func speaker(_ output: String, isDisplay: Bool = true, settable: Bool = false, _ monitors: [(uuid: String, name: String)], externals: Int? = nil) -> String? {
        MonitorKey.Routing.speaker(
            output: output, isDisplay: isDisplay, systemSetsVolume: settable,
            monitors: monitors, externals: externals ?? monitors.count
        )
    }

    func testFindsTheMonitorByName() {
        XCTAssertEqual(speaker("MAG 274QF", two), "A")
        XCTAssertEqual(speaker("Dell U2723QE", two), "B")
    }

    func testASingleMonitorNeedsNoName() {
        XCTAssertEqual(speaker("HDMI", [two[0]]), "A")
        XCTAssertNil(speaker("HDMI", two), "a guess would turn up the wrong one")
        XCTAssertNil(speaker("HDMI", []))
    }

    /// The sound may be going to a television that never answers.
    func testASilentSecondDisplayMakesItAGuess() {
        XCTAssertNil(speaker("LG TV", [two[0]], externals: 2))
        XCTAssertEqual(speaker("MAG 274QF", [two[0]], externals: 2), "A")
    }

    func testTwoOfAKindAreNotGuessedBetween() {
        XCTAssertNil(speaker("MAG 274QF", [two[0], (uuid: "C", name: "MAG 274QF")]))
    }

    func testWhatTheSystemCanSetStaysTheSystems() {
        XCTAssertNil(speaker("MAG 274QF", settable: true, two))
        XCTAssertNil(speaker("AirPods Pro", isDisplay: false, [two[0]]))
    }
}

final class MonitorInputTests: XCTestCase {

    private let inputs = MonitorInput.standard

    func testFindsTheInputInUseWhateverTheHighByteHolds() {
        XCTAssertEqual(inputs.matching(code: 0x0F)?.name, "DP 1")
        XCTAssertEqual(inputs.matching(code: 0x1A11)?.name, "HDMI 1")
        XCTAssertNil(inputs.matching(code: 0x55))
    }

    func testOffersTheShownOnesAndTheOneInUse() {
        XCTAssertEqual(inputs.offered(current: 0x0F).map(\.name), ["DP 1", "HDMI 1", "HDMI 2", "USB-C"])
        XCTAssertEqual(inputs.offered(current: 0x10).map(\.name), ["DP 1", "DP 2", "HDMI 1", "HDMI 2", "USB-C"])
    }

    func testTheShortcutGoesAround() {
        XCTAssertEqual(inputs.next(after: 0x0F)?.name, "HDMI 1")
        XCTAssertEqual(inputs.next(after: 0x1B)?.name, "DP 1")
        XCTAssertEqual(inputs.next(after: nil)?.name, "DP 1")
        XCTAssertEqual(inputs.next(after: 0x55)?.name, "DP 1")
    }

    func testTheShortcutStaysWhenThereIsNowhereElse() {
        let one = [MonitorInput(name: "DP 1", code: 0x0F)]
        XCTAssertNil(one.next(after: 0x0F))
        XCTAssertNil([MonitorInput]().next(after: 0x0F))
    }

    func testStandardIsEqualToItselfAcrossReads() throws {
        let data = try JSONEncoder().encode(inputs)
        XCTAssertEqual(try JSONDecoder().decode([MonitorInput].self, from: data), MonitorInput.standard)
    }
}

final class BrightnessScheduleTests: XCTestCase {

    private var istanbul: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Istanbul")!
        return calendar
    }

    private func date(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    // MARK: The sun

    /// Published times for İstanbul: 08:24 and 17:39 on the winter solstice,
    /// 05:32 and 20:39 on the summer one.
    func testTheSunOverIstanbul() throws {
        let place = try XCTUnwrap(SunPlace.named("İstanbul"))
        for (day, rise, set) in [
            ("2026-12-21T09:00:00Z", 8 * 60 + 25, 17 * 60 + 39),
            ("2026-06-21T09:00:00Z", 5 * 60 + 32, 20 * 60 + 39),
        ] {
            let sun = try XCTUnwrap(SunTimes.day(date(day), latitude: place.latitude, longitude: place.longitude, calendar: istanbul))
            XCTAssertEqual(BrightnessSchedule.minute(of: sun.sunrise, calendar: istanbul), Double(rise), accuracy: 4)
            XCTAssertEqual(BrightnessSchedule.minute(of: sun.sunset, calendar: istanbul), Double(set), accuracy: 4)
        }
    }

    func testTheDayIsTheLocalOneFarFromGreenwich() throws {
        var calendar = Calendar(identifier: .gregorian)
        for (city, zone) in [("Sydney", "Australia/Sydney"), ("Los Angeles", "America/Los_Angeles")] {
            calendar.timeZone = TimeZone(identifier: zone)!
            let place = try XCTUnwrap(SunPlace.named(city))
            // Late evening and early morning, where a day number slips.
            for hour in [1, 23] {
                let moment = calendar.date(from: DateComponents(year: 2026, month: 3, day: 20, hour: hour))!
                let sun = try XCTUnwrap(SunTimes.day(moment, latitude: place.latitude, longitude: place.longitude, calendar: calendar))
                XCTAssertTrue(calendar.isDate(sun.sunrise, inSameDayAs: moment), "\(city) \(hour)")
                XCTAssertTrue(calendar.isDate(sun.sunset, inSameDayAs: moment), "\(city) \(hour)")
            }
        }
    }

    func testNoSunriseInAPolarNight() {
        XCTAssertNil(SunTimes.day(date("2026-12-21T09:00:00Z"), latitude: 78.2, longitude: 15.6, calendar: istanbul))
    }

    func testGuessesTheCityFromTheTimeZone() {
        XCTAssertEqual(SunPlace.guess(for: TimeZone(identifier: "Europe/Istanbul")!).id, "İstanbul")
        XCTAssertEqual(SunPlace.guess(for: TimeZone(identifier: "Asia/Tokyo")!).id, "Tokyo")
        XCTAssertEqual(Set(SunPlace.all.map(\.id)).count, SunPlace.all.count)
    }

    // MARK: The day

    private let day = BrightnessSchedule().changes(sun: (sunrise: 500, sunset: 1050))

    func testLevelsThroughTheDay() {
        func level(_ minute: Double) -> Double? { BrightnessSchedule.level(at: minute, in: day) }
        XCTAssertEqual(level(100), -10, "the night's level carries past midnight")
        XCTAssertEqual(level(500), -10, "a change starts from where it was")
        XCTAssertEqual(level(505)!, 45, accuracy: 0.001)
        XCTAssertEqual(level(700), 100)
        XCTAssertEqual(level(1100), 40)
        XCTAssertEqual(level(1439), -10)
    }

    func testAChangeJustBeforeMidnightGlidesAcrossIt() {
        let schedule = BrightnessSchedule(rules: [
            .init(moment: .time(480), level: 100), .init(moment: .time(1435), level: 0),
        ])
        let changes = schedule.changes(sun: nil)
        XCTAssertEqual(BrightnessSchedule.level(at: 0, in: changes)!, 50, accuracy: 0.001)
        XCTAssertEqual(BrightnessSchedule.level(at: 6, in: changes), 0)
    }

    func testSwitchedOffRulesAndAMissingSunAreLeftOut() {
        var schedule = BrightnessSchedule()
        XCTAssertEqual(schedule.changes(sun: nil).map(\.level), [-10])
        schedule.rules[2].isOn = false
        XCTAssertTrue(schedule.changes(sun: nil).isEmpty)
        XCTAssertNil(BrightnessSchedule.level(at: 10, in: []))
        XCTAssertTrue(BrightnessSchedule.hours(of: []).isEmpty)
    }

    func testWaitsUntilSomethingCanChange() {
        XCTAssertEqual(BrightnessSchedule.pause(at: 503, in: day), 10)
        XCTAssertEqual(BrightnessSchedule.pause(at: 497, in: day), 180)
        XCTAssertEqual(BrightnessSchedule.pause(at: 700, in: day), 600)
        XCTAssertEqual(BrightnessSchedule.pause(at: 700, in: []), 600)
        let late = BrightnessSchedule(rules: [.init(moment: .time(1435), level: 0)]).changes(sun: nil)
        XCTAssertEqual(BrightnessSchedule.pause(at: 2, in: late), 10, "still gliding from before midnight")
    }

    func testTwentyFourColumns() {
        let hours = BrightnessSchedule.hours(of: day)
        XCTAssertEqual(hours.count, 24)
        XCTAssertEqual(hours[0], -10)
        XCTAssertEqual(hours[12], 100)
        XCTAssertEqual(hours[20], 40)
        XCTAssertEqual(hours[23], -10)
    }

    // MARK: Overruled by hand

    func testKeepsQuietUntilTheNextDaysFirstChange() {
        let schedule = BrightnessSchedule(place: "İstanbul")
        // Half past eleven at night, local time.
        let resumed = schedule.resumes(after: date("2026-12-21T20:30:00Z"), calendar: istanbul)
        let parts = istanbul.dateComponents([.day, .hour], from: resumed)
        XCTAssertEqual(parts.day, 22)
        XCTAssertEqual(parts.hour, 8)
    }

    /// Half past midnight belongs to the evening before it.
    func testAChangeAfterMidnightIsQuietOnlyUntilThisMorning() {
        let schedule = BrightnessSchedule(place: "İstanbul")
        let resumed = schedule.resumes(after: date("2026-12-21T21:30:00Z"), calendar: istanbul)
        let parts = istanbul.dateComponents([.day, .hour], from: resumed)
        XCTAssertEqual(parts.day, 22)
        XCTAssertEqual(parts.hour, 8)
    }

    func testValuesFromAFileAreBroughtBackIntoRange() throws {
        let wild = BrightnessSchedule(rules: [
            .init(moment: .time(.max), level: 1e30), .init(moment: .time(-5), level: -1e30),
        ])
        let read = try JSONDecoder().decode(BrightnessSchedule.self, from: JSONEncoder().encode(wild))
        XCTAssertEqual(read.rules.map(\.moment), [.time(1439), .time(0)])
        XCTAssertEqual(read.rules.map(\.level), [100, BrightnessScale.lowest])
    }

    func testRoundTrip() throws {
        let schedule = BrightnessSchedule(place: "İzmir", displays: ["A"])
        let back = try JSONDecoder().decode(BrightnessSchedule.self, from: JSONEncoder().encode(schedule))
        XCTAssertEqual(back, schedule)
    }
}

final class MonitorViewTests: XCTestCase {

    func testAnImpossibleInputCodeIsRefused() throws {
        let data = try JSONEncoder().encode([MonitorInput(name: "HDMI", code: 70_000)])
        XCTAssertThrowsError(try JSONDecoder().decode([MonitorInput].self, from: data))
    }

    func testInputCodesReadBothWays() {
        XCTAssertEqual(MonitorInput.text(for: 15), "0x0F")
        XCTAssertEqual(MonitorInput.code(from: "0x1B"), 27)
        XCTAssertEqual(MonitorInput.code(from: " 27 "), 27)
        XCTAssertEqual(MonitorInput.code(from: "1b"), 27)
        for wrong in ["", "0", "0x100", "256", "-3", "HDMI"] {
            XCTAssertNil(MonitorInput.code(from: wrong), wrong)
        }
    }

    func testChipsWrapOntoANewLine() {
        let chip = CGSize(width: 100, height: 24)
        let frames = LitheFlow.arrange([chip, chip, chip], width: 250, spacing: 8)
        XCTAssertEqual(frames.map(\.minX), [0, 108, 0])
        XCTAssertEqual(frames.map(\.minY), [0, 0, 32])
    }

    func testDarkerIsShorterAndNeverAsTallAsBacklight() {
        XCTAssertLessThan(LitheDayChart.share(of: -40), LitheDayChart.share(of: -10))
        XCTAssertLessThan(LitheDayChart.share(of: -1), LitheDayChart.share(of: 0))
        XCTAssertEqual(LitheDayChart.share(of: 100), 1, accuracy: 0.001)
    }
}

final class ArrangementTests: XCTestCase {

    private func place(_ x: Int, rotation: Int = 0) -> Arrangement.Place {
        .init(mode: "2560x1440@180", x: x, y: 0, rotation: rotation)
    }
    private lazy var good = Arrangement(places: ["A": place(0), "B": place(2560)])
    private lazy var swapped = Arrangement(places: ["A": place(2560), "B": place(0)])
    private let start = Date(timeIntervalSince1970: 1_000_000)

    func testFindsWhatMoved() {
        XCTAssertEqual(good.misplaced(in: swapped), ["A", "B"])
        XCTAssertEqual(good.misplaced(in: Arrangement(places: ["A": place(0), "B": place(2560, rotation: 90)])), ["B"])
        XCTAssertTrue(good.misplaced(in: good).isEmpty)
    }

    func testAMissingDisplayIsNotAMixUp() {
        XCTAssertTrue(good.misplaced(in: Arrangement(places: ["A": place(0)])).isEmpty)
    }

    func testAMixUpAfterWakingIsPutBackOnce() {
        var watch = ArrangementWatch()
        watch.disturbed(at: start)
        XCTAssertEqual(watch.settled(swapped, remembered: good, at: start + 5), .restore(["A", "B"]))
        // It did not take. It is not fought over; it is the arrangement now.
        XCTAssertEqual(watch.settled(swapped, remembered: good, at: start + 9), .remember)
    }

    func testAChangeMadeLaterIsMeant() {
        var watch = ArrangementWatch()
        watch.disturbed(at: start)
        XCTAssertEqual(watch.settled(swapped, remembered: good, at: start + 60), .remember)
    }

    func testAChangeAskedForWhileWakingIsMeant() {
        var watch = ArrangementWatch()
        watch.disturbed(at: start)
        watch.trust()
        XCTAssertEqual(watch.settled(swapped, remembered: good, at: start + 5), .remember)
    }

    func testAllWellAfterWakingEndsTheSuspicion() {
        var watch = ArrangementWatch()
        watch.disturbed(at: start)
        XCTAssertEqual(watch.settled(good, remembered: good, at: start + 5), .nothing)
        XCTAssertEqual(watch.settled(swapped, remembered: good, at: start + 10), .remember)
    }

    func testAnUnknownSetIsRemembered() {
        var watch = ArrangementWatch()
        watch.disturbed(at: start)
        XCTAssertEqual(watch.settled(good, remembered: nil, at: start + 5), .remember)
        XCTAssertEqual(watch.settled(Arrangement(places: [:]), remembered: good, at: start + 5), .nothing)
    }
}
