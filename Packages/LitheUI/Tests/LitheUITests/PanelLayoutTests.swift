import XCTest
@testable import LitheUI

final class PanelLayoutTests: XCTestCase {

    // MARK: Standard

    func testStandardIsThePanelAsItWasWithTheSceneRow() {
        let layout = PanelLayout.standard
        XCTAssertEqual(layout.visible(.slider), [.brightness, .volume, .scenes])
        XCTAssertEqual(layout.visible(.toggle), [.micMute, .keepAwake, .presentation, .smoothScroll, .dockLock, .dpi])
        XCTAssertEqual(layout.visible(.subject), [.display, .profiles, .monitor])
        XCTAssertEqual(layout.available(.toggle), [.keepMic, .headphones, .builtInDisplayOff, .xdrBoost])
        XCTAssertTrue(layout.available(.slider).isEmpty)
        XCTAssertTrue(layout.isStandard)
    }

    // MARK: Hiding and showing

    func testHiddenItemWaitsUnderAvailable() {
        var layout = PanelLayout.standard
        layout.hide(.presentation)
        XCTAssertFalse(layout.visible(.toggle).contains(.presentation))
        XCTAssertTrue(layout.available(.toggle).contains(.presentation))
        XCTAssertFalse(layout.isStandard)
    }

    func testShownItemJoinsAtTheEndOfItsKind() {
        var layout = PanelLayout.standard
        layout.show(.headphones)
        XCTAssertEqual(layout.visible(.toggle).last, .headphones)

        layout.hide(.micMute)
        layout.show(.micMute)
        XCTAssertEqual(layout.visible(.toggle), [.keepAwake, .presentation, .smoothScroll, .dockLock, .dpi, .headphones, .micMute])
    }

    func testShowingAVisibleItemChangesNothing() {
        var layout = PanelLayout.standard
        layout.show(.dpi)
        XCTAssertEqual(layout, .standard)
    }

    func testEveryItemOfAKindCanBeHiddenAndBroughtBack() {
        var layout = PanelLayout.standard
        layout.hide(.brightness)
        layout.hide(.volume)
        layout.hide(.scenes)
        XCTAssertTrue(layout.visible(.slider).isEmpty)
        layout.show(.volume)
        XCTAssertEqual(layout.visible(.slider), [.volume])
    }

    // MARK: Moving

    func testMovingForwardLandsAfterTheTarget() {
        var layout = PanelLayout.standard
        layout.move(.micMute, to: .smoothScroll)
        XCTAssertEqual(layout.visible(.toggle), [.keepAwake, .presentation, .smoothScroll, .micMute, .dockLock, .dpi])
    }

    func testMovingBackLandsBeforeTheTarget() {
        var layout = PanelLayout.standard
        layout.move(.dpi, to: .keepAwake)
        XCTAssertEqual(layout.visible(.toggle), [.micMute, .dpi, .keepAwake, .presentation, .smoothScroll, .dockLock])
    }

    func testMovingAcrossKindsIsRefused() {
        var layout = PanelLayout.standard
        layout.move(.micMute, to: .display)
        XCTAssertEqual(layout, .standard)
    }

    func testKeyboardStepsSkipHiddenItemsAndStopAtTheEnds() {
        var layout = PanelLayout.standard
        layout.hide(.presentation)
        layout.moveLater(.keepAwake)
        XCTAssertEqual(layout.visible(.toggle), [.micMute, .smoothScroll, .keepAwake, .dockLock, .dpi])

        layout.moveEarlier(.micMute)
        XCTAssertEqual(layout.visible(.toggle).first, .micMute)
        layout.moveLater(.dpi)
        XCTAssertEqual(layout.visible(.toggle).last, .dpi)
    }

    func testArrangeKeepsHiddenItemsWhereTheyAre() {
        var layout = PanelLayout.standard
        layout.hide(.presentation)
        layout.arrange(.toggle, as: [.dpi, .micMute, .keepAwake, .smoothScroll, .dockLock])
        XCTAssertEqual(layout.visible(.toggle), [.dpi, .micMute, .keepAwake, .smoothScroll, .dockLock])
        XCTAssertEqual(layout.available(.toggle), [.presentation, .keepMic, .headphones, .builtInDisplayOff, .xdrBoost])
    }

    func testArrangeRefusesASequenceThatIsNotTheShownItems() {
        var layout = PanelLayout.standard
        layout.arrange(.toggle, as: [.dpi, .micMute])
        XCTAssertEqual(layout, .standard)
        layout.arrange(.toggle, as: [.micMute, .keepAwake, .presentation, .smoothScroll, .dockLock, .keepMic])
        XCTAssertEqual(layout, .standard)
    }

    func testResetBringsBackTheStandardPanel() {
        var layout = PanelLayout.standard
        layout.hide(.volume)
        layout.show(.xdrBoost)
        layout.move(.monitor, to: .display)
        layout.reset()
        XCTAssertEqual(layout, .standard)
    }

    // MARK: Stored form

    func testRoundTripsThroughJSON() throws {
        var layout = PanelLayout.standard
        layout.hide(.profiles)
        layout.show(.keepMic)
        layout.move(.keepMic, to: .micMute)
        let data = try JSONEncoder().encode(layout)
        XCTAssertEqual(try JSONDecoder().decode(PanelLayout.self, from: data), layout)
    }

    func testUnknownNamesAreSkippedAndMissingItemsArriveHidden() throws {
        // Written by some other version: one name this one has never heard
        // of, and most of today's items missing.
        let json = #"{"order":["volume","teleport","micMute","display"],"hidden":["teleport"]}"#
        let layout = try JSONDecoder().decode(PanelLayout.self, from: Data(json.utf8))
        XCTAssertEqual(layout.visible(.slider), [.volume])
        XCTAssertEqual(layout.visible(.toggle), [.micMute])
        XCTAssertEqual(layout.visible(.subject), [.display])
        XCTAssertEqual(Set(layout.order), Set(PanelItem.allCases))
        XCTAssertTrue(layout.available(.slider).contains(.brightness))
    }

    // MARK: Store

    @MainActor
    func testStoreStartsStandardAndRemembers() throws {
        let suite = "PanelLayoutTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let first = PanelLayoutStore(defaults: defaults)
        XCTAssertEqual(first.layout, .standard)
        first.update { $0.hide(.dockLock) }

        let second = PanelLayoutStore(defaults: defaults)
        XCTAssertFalse(second.layout.isVisible(.dockLock))
        XCTAssertTrue(second.layout.available(.toggle).contains(.dockLock))
    }

    // MARK: Card grid

    func testCardGridUsesTwoColumnsOnlyWhenBothFit() {
        let items = [
            LitheCardGrid.Item(fullWidth: false) { _ in 100 },
            LitheCardGrid.Item(fullWidth: false) { _ in 50 },
            LitheCardGrid.Item(fullWidth: false) { _ in 30 },
            LitheCardGrid.Item(fullWidth: true) { _ in 20 },
        ]
        let wide = LitheCardGrid.arrange(width: 700, spacing: 10, minColumnWidth: 300, items: items)
        XCTAssertEqual(wide[0], CGRect(x: 0, y: 0, width: 345, height: 100))
        XCTAssertEqual(wide[1], CGRect(x: 355, y: 0, width: 345, height: 50))
        // The third goes under the shorter column.
        XCTAssertEqual(wide[2], CGRect(x: 355, y: 60, width: 345, height: 30))
        // The full-width card starts below both.
        XCTAssertEqual(wide[3], CGRect(x: 0, y: 110, width: 700, height: 20))

        let narrow = LitheCardGrid.arrange(width: 500, spacing: 10, minColumnWidth: 300, items: items)
        XCTAssertEqual(narrow.map(\.minY), [0, 110, 170, 210])
        XCTAssertTrue(narrow.allSatisfy { $0.width == 500 })
    }
}
