import XCTest
@testable import LitheUI

final class LaunchKindTests: XCTestCase {

    func testSomeoneNew() {
        XCTAssertEqual(LaunchKind(last: nil, current: "1.2.0", hasSetup: false), .first)
    }

    func testAnUpdateFromBeforeTheNoteWasKept() {
        XCTAssertEqual(LaunchKind(last: nil, current: "1.2.0", hasSetup: true), .updated(from: nil))
    }

    func testUpdateAndSameVersion() {
        XCTAssertEqual(LaunchKind(last: "1.0.1", current: "1.2.0", hasSetup: true), .updated(from: "1.0.1"))
        XCTAssertEqual(LaunchKind(last: "1.2.0", current: "1.2.0", hasSetup: true), .same)
        XCTAssertEqual(LaunchKind(last: "1.9.0", current: "1.10.0", hasSetup: true), .updated(from: "1.9.0"))
    }

    func testWhatAnUpdateBrings() {
        XCTAssertTrue(LaunchKind.updated(from: "1.2.0").brings("1.3.0"))
        XCTAssertTrue(LaunchKind.updated(from: "1.0.1").brings("1.3.0"))
        XCTAssertTrue(LaunchKind.updated(from: nil).brings("1.3.0"))
        XCTAssertFalse(LaunchKind.updated(from: "1.3.0").brings("1.3.0"))
        XCTAssertFalse(LaunchKind.updated(from: "1.3.1").brings("1.3.0"))
        XCTAssertFalse(LaunchKind.first.brings("1.3.0"))
        XCTAssertFalse(LaunchKind.same.brings("1.3.0"))
    }

    func testGoingBackIsNotAnUpdate() {
        XCTAssertEqual(LaunchKind(last: "1.3.0", current: "1.2.0", hasSetup: true), .same)
    }
}

final class WelcomeChoiceTests: XCTestCase {

    private func standard(_ after: Set<WelcomeChoice>) -> PanelLayout {
        var layout = PanelLayout.standard
        layout.adapt(from: layout.choices, to: after)
        return layout
    }

    func testTheStandardPanelShowsEveryChoice() {
        XCTAssertEqual(PanelLayout.standard.choices, Set(WelcomeChoice.allCases))
        XCTAssertTrue(standard(Set(WelcomeChoice.allCases)).isStandard)
    }

    func testUnchosenThingsWaitUnderAvailable() {
        let layout = standard([.microphone])
        XCTAssertEqual(layout.visible(.toggle), [.micMute])
        XCTAssertEqual(layout.visible(.slider), [.volume])
        XCTAssertTrue(layout.available(.toggle).contains(.dpi))
        XCTAssertEqual(layout.order.count, PanelItem.allCases.count)
        XCTAssertEqual(layout.choices, [.microphone])
    }

    func testNothingChosenStillLeavesAPanel() {
        XCTAssertEqual(standard([]).visible(.slider), [.volume])
    }

    /// Opened again from Settings: an arranged panel keeps its arrangement.
    func testComingBackChangesOnlyTheDifference() {
        var layout = PanelLayout.standard
        layout.show(.headphones)
        layout.move(.dpi, to: .micMute)
        layout.hide(.presentation)
        let arranged = layout
        layout.adapt(from: layout.choices, to: layout.choices)
        XCTAssertEqual(layout, arranged)

        layout.adapt(from: layout.choices, to: layout.choices.subtracting([.mouse]))
        XCTAssertEqual(layout.visible(.toggle), [.dpi, .micMute, .keepAwake, .headphones])
    }

    func testOnlyTheMouseNeedsThePermission() {
        XCTAssertEqual(WelcomeChoice.allCases.filter { $0.permission == .accessibility }, [.mouse])
    }
}

final class SettingsArchiveTests: XCTestCase {

    private func sample() -> SettingsArchive {
        SettingsArchive(
            appVersion: "1.2.0",
            preferences: [
                "language": "tr",
                "brightness.dimByUUID": ["A": -20.0],
                "panelLayout": Data([1, 2, 3]),
                "SULastCheckTime": Date(),
                "NSWindow Frame LitheWindow": "0 0 1 1",
                "virtualHiDPI.saved": Data([9]),
                "carriedOverEarlierBuilds": true,
            ],
            profiles: Data("[]".utf8),
            network: nil
        )
    }

    func testOnlySettingsTravel() {
        XCTAssertEqual(Set(sample().preferences.keys), ["language", "brightness.dimByUUID", "panelLayout"])
    }

    func testRoundTrip() throws {
        let back = try SettingsArchive(data: sample().encoded())
        XCTAssertEqual(back.appVersion, "1.2.0")
        XCTAssertEqual(back.preferences["language"] as? String, "tr")
        XCTAssertEqual(back.preferences["brightness.dimByUUID"] as? [String: Double], ["A": -20])
        XCTAssertEqual(back.preferences["panelLayout"] as? Data, Data([1, 2, 3]))
        XCTAssertEqual(back.profiles, Data("[]".utf8))
        XCTAssertNil(back.network)
    }

    /// A file made by hand cannot reach a key that does not travel.
    func testForeignKeysAreDroppedOnTheWayIn() throws {
        let data = try PropertyListSerialization.data(
            fromPropertyList: [
                "LitheSettings": 1,
                "preferences": ["SUFeedURL": "https://example.com/feed.xml", "language": "en"],
            ] as [String: Any],
            format: .binary, options: 0
        )
        XCTAssertEqual(Set(try SettingsArchive(data: data).preferences.keys), ["language"])
    }

    func testRefusesWhatIsNotOurs() throws {
        XCTAssertThrowsError(try SettingsArchive(data: Data("hello".utf8))) {
            XCTAssertEqual($0 as? SettingsArchive.Failure, .unreadable)
        }
        let other = try PropertyListSerialization.data(fromPropertyList: ["a": 1], format: .xml, options: 0)
        XCTAssertThrowsError(try SettingsArchive(data: other)) {
            XCTAssertEqual($0 as? SettingsArchive.Failure, .unreadable)
        }
    }

    /// Half a file would clear every setting and put none back.
    func testRefusesAFileWithoutPreferences() throws {
        for root in [["LitheSettings": 1], ["LitheSettings": 1, "preferences": "x"]] as [[String: Any]] {
            let data = try PropertyListSerialization.data(fromPropertyList: root, format: .xml, options: 0)
            XCTAssertThrowsError(try SettingsArchive(data: data)) {
                XCTAssertEqual($0 as? SettingsArchive.Failure, .unreadable)
            }
        }
    }

    func testRefusesALaterFormat() throws {
        let later = try PropertyListSerialization.data(fromPropertyList: ["LitheSettings": 2], format: .xml, options: 0)
        XCTAssertThrowsError(try SettingsArchive(data: later)) {
            XCTAssertEqual($0 as? SettingsArchive.Failure, .newer)
        }
    }
}
