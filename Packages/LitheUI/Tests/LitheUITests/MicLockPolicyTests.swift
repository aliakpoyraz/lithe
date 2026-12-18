import XCTest
@testable import LitheUI

final class MicLockPolicyTests: XCTestCase {

    private let builtIn = "BuiltInMicrophoneDevice"
    private let airpods = "AC-1D-DF-12-34-56:input"
    private let usb = "AppleUSBAudioEngine:Yeti"

    private var both: Set<String> { [builtIn, airpods] }
    private var all: Set<String> { [builtIn, airpods, usb] }

    // MARK: Undoing the system's switch

    func testSwitchRightAfterArrivalIsUndone() {
        var policy = MicLockPolicy()
        XCTAssertNil(policy.devicesChanged(added: [airpods], removed: [], current: builtIn,
                                           available: both, preferred: builtIn, at: 100))
        XCTAssertEqual(policy.inputChanged(to: airpods, available: both, preferred: builtIn, at: 100.4), builtIn)
    }

    /// CoreAudio may report the switch before the device that caused it.
    func testSwitchReportedBeforeArrivalIsStillUndone() {
        var policy = MicLockPolicy()
        XCTAssertNil(policy.inputChanged(to: airpods, available: both, preferred: builtIn, at: 100))
        XCTAssertEqual(policy.chosen, airpods, "looks like a choice until the arrival shows up")
        XCTAssertEqual(policy.devicesChanged(added: [airpods], removed: [], current: airpods,
                                             available: both, preferred: builtIn, at: 100.2), builtIn)
        XCTAssertNil(policy.chosen, "the earlier reading is taken back")
    }

    func testOwnRevertIsNotUndoneAgain() {
        var policy = MicLockPolicy()
        _ = policy.devicesChanged(added: [airpods], removed: [], current: builtIn,
                                  available: both, preferred: builtIn, at: 100)
        XCTAssertEqual(policy.inputChanged(to: airpods, available: both, preferred: builtIn, at: 100.1), builtIn)
        XCTAssertNil(policy.inputChanged(to: builtIn, available: both, preferred: builtIn, at: 100.4))
    }

    func testTugOfWarIsCapped() {
        var policy = MicLockPolicy()
        _ = policy.devicesChanged(added: [airpods], removed: [], current: builtIn,
                                  available: both, preferred: builtIn, at: 100)
        var reverts = 0
        for step in 0..<10 {
            let time = 100 + Double(step) * 0.5
            if policy.inputChanged(to: airpods, available: both, preferred: builtIn, at: time) != nil { reverts += 1 }
            _ = policy.inputChanged(to: builtIn, available: both, preferred: builtIn, at: time + 0.1)
        }
        XCTAssertEqual(reverts, MicLockPolicy.maxRevertsPerArrival)
    }

    // MARK: Not fighting the person

    func testSwitchLongAfterArrivalIsAChoice() {
        var policy = MicLockPolicy()
        _ = policy.devicesChanged(added: [airpods], removed: [], current: builtIn,
                                  available: both, preferred: builtIn, at: 100)
        XCTAssertNil(policy.inputChanged(to: airpods, available: both, preferred: builtIn, at: 130))
        XCTAssertEqual(policy.chosen, airpods)
    }

    func testPickInLitheRightAfterArrivalIsKept() {
        var policy = MicLockPolicy()
        _ = policy.devicesChanged(added: [airpods], removed: [], current: builtIn,
                                  available: both, preferred: builtIn, at: 100)
        policy.userChose(airpods, preferred: builtIn)
        XCTAssertNil(policy.inputChanged(to: airpods, available: both, preferred: builtIn, at: 100.5))
    }

    /// A deliberate USB microphone is what gets defended when headphones arrive,
    /// not the built-in one.
    func testChoiceIsDefendedInsteadOfPreferred() {
        var policy = MicLockPolicy()
        policy.userChose(usb, preferred: builtIn)
        _ = policy.devicesChanged(added: [airpods], removed: [], current: usb,
                                  available: all, preferred: builtIn, at: 200)
        XCTAssertEqual(policy.inputChanged(to: airpods, available: all, preferred: builtIn, at: 200.3), usb)
    }

    func testChoiceEndsWhenItsDeviceLeaves() {
        var policy = MicLockPolicy()
        policy.userChose(airpods, preferred: builtIn)
        XCTAssertEqual(policy.anchor(available: both, preferred: builtIn), airpods)

        _ = policy.devicesChanged(added: [], removed: [airpods], current: builtIn,
                                  available: [builtIn], preferred: builtIn, at: 300)
        XCTAssertNil(policy.chosen)

        // Next day the headphones come back and take the input: undone again.
        _ = policy.devicesChanged(added: [airpods], removed: [], current: builtIn,
                                  available: both, preferred: builtIn, at: 90_000)
        XCTAssertEqual(policy.inputChanged(to: airpods, available: both, preferred: builtIn, at: 90_000.3), builtIn)
    }

    func testChoosingPreferredClearsTheChoice() {
        var policy = MicLockPolicy()
        policy.userChose(usb, preferred: builtIn)
        policy.userChose(builtIn, preferred: builtIn)
        XCTAssertNil(policy.chosen)
    }

    func testFallbackAfterDepartureIsNeitherChoiceNorUndone() {
        var policy = MicLockPolicy()
        policy.userChose(usb, preferred: builtIn)
        _ = policy.devicesChanged(added: [], removed: [usb], current: airpods,
                                  available: both, preferred: builtIn, at: 400)
        XCTAssertNil(policy.inputChanged(to: airpods, available: both, preferred: builtIn, at: 400.2))
        XCTAssertNil(policy.chosen)
    }

    // MARK: Nothing to stand on

    func testNoPreferredMicrophoneMeansNothingHappens() {
        var policy = MicLockPolicy()
        _ = policy.devicesChanged(added: [airpods], removed: [], current: nil,
                                  available: [airpods], preferred: nil, at: 100)
        XCTAssertNil(policy.inputChanged(to: airpods, available: [airpods], preferred: nil, at: 100.2))
    }

    func testPreferredMicrophoneUnpluggedMeansNothingHappens() {
        var policy = MicLockPolicy()
        _ = policy.devicesChanged(added: [airpods], removed: [], current: builtIn,
                                  available: both, preferred: usb, at: 100)
        XCTAssertNil(policy.inputChanged(to: airpods, available: both, preferred: usb, at: 100.2))
    }

    /// The preferred microphone arriving and being taken by the system is
    /// exactly what the lock wants.
    func testMoveOntoPreferredIsNeverUndone() {
        var policy = MicLockPolicy()
        policy.userChose(airpods, preferred: usb)
        _ = policy.devicesChanged(added: [usb], removed: [], current: airpods,
                                  available: all, preferred: usb, at: 100)
        XCTAssertNil(policy.inputChanged(to: usb, available: all, preferred: usb, at: 100.2))
        XCTAssertNil(policy.chosen)
    }
}

final class HeadsetMatchingTests: XCTestCase {

    func testAddressFormsNormaliseAlike() {
        let forms = ["ac-1d-df-12-34-56", "AC:1D:DF:12:34:56", "AC-1D-DF-12-34-56"]
        XCTAssertEqual(Set(forms.map(HeadsetMatching.normalizedAddress)), ["ac1ddf123456"])
    }

    func testCoreAudioUIDMatchesItsAddress() {
        XCTAssertTrue(HeadsetMatching.audioDevice(
            uid: "AC-1D-DF-12-34-56:output", name: "AirPods", belongsTo: "ac-1d-df-12-34-56", named: "Kulaklık"))
        XCTAssertFalse(HeadsetMatching.audioDevice(
            uid: "AC-1D-DF-12-34-57:output", name: "AirPods", belongsTo: "ac-1d-df-12-34-56", named: "Kulaklık"))
        XCTAssertFalse(HeadsetMatching.audioDevice(
            uid: "BuiltInSpeakerDevice", name: "MacBook Pro Speakers", belongsTo: "ac-1d-df-12-34-56", named: "AirPods"))
    }

    func testNameIsTheFallback() {
        XCTAssertTrue(HeadsetMatching.audioDevice(
            uid: "some-opaque-uid", name: "Sony WH-1000XM5", belongsTo: "ac-1d-df-12-34-56", named: "Sony WH-1000XM5"))
        XCTAssertFalse(HeadsetMatching.audioDevice(
            uid: "some-opaque-uid", name: "", belongsTo: "ac-1d-df-12-34-56", named: ""))
    }

    func testToggleTarget() {
        let ids = ["a", "b", "c"]
        XCTAssertEqual(HeadsetMatching.toggleTarget(ids: ids, connected: [], lastUsed: "b"), "b")
        XCTAssertEqual(HeadsetMatching.toggleTarget(ids: ids, connected: ["c"], lastUsed: "gone"), "c")
        XCTAssertEqual(HeadsetMatching.toggleTarget(ids: ids, connected: [], lastUsed: nil), "a")
        XCTAssertNil(HeadsetMatching.toggleTarget(ids: [], connected: [], lastUsed: "a"))
    }

    func testSymbols() {
        XCTAssertEqual(HeadsetMatching.symbol(name: "Ali's AirPods Pro", minorClass: 0x06), "airpodspro")
        XCTAssertEqual(HeadsetMatching.symbol(name: "JBL Flip 6", minorClass: 0x05), "hifispeaker")
        XCTAssertEqual(HeadsetMatching.symbol(name: "WH-1000XM5", minorClass: 0x06), "headphones")
    }
}
