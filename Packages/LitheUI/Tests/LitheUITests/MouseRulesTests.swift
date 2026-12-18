import XCTest
@testable import LitheUI

final class MouseRulesTests: XCTestCase {

    // MARK: Wheel

    private let sample = WheelAxes(
        vertical: WheelDelta(line: -3, point: -30, fixed: -2.75),
        horizontal: WheelDelta(line: 1, point: 10, fixed: 0.5)
    )

    func testNothingReversedLeavesTheEventAlone() {
        XCTAssertEqual(sample.reversed(vertical: false, horizontal: false), sample)
    }

    func testVerticalOnlyFlipsEveryUnitOfThatAxisAndNothingElse() {
        let result = sample.reversed(vertical: true, horizontal: false)
        XCTAssertEqual(result.vertical, WheelDelta(line: 3, point: 30, fixed: 2.75))
        XCTAssertEqual(result.horizontal, sample.horizontal)
    }

    func testHorizontalOnlyFlipsEveryUnitOfThatAxisAndNothingElse() {
        let result = sample.reversed(vertical: false, horizontal: true)
        XCTAssertEqual(result.vertical, sample.vertical)
        XCTAssertEqual(result.horizontal, WheelDelta(line: -1, point: -10, fixed: -0.5))
    }

    func testReversingTwiceIsTheOriginal() {
        let twice = sample.reversed(vertical: true, horizontal: true).reversed(vertical: true, horizontal: true)
        XCTAssertEqual(twice, sample)
    }

    // MARK: Map

    func testStandardMapGoesBackAndForwardAndLeavesTheMiddleButton() {
        let map = MouseButtonMap.standard
        XCTAssertEqual(map[.middle], MouseAction.none)
        XCTAssertEqual(map[.back], .back)
        XCTAssertEqual(map[.forward], .forward)
        XCTAssertTrue(map.isActive)
    }

    func testLeftAndRightAreNeverMapped() {
        var map = MouseButtonMap.standard
        for button in MouseButton.allCases { map[button] = .missionControl }
        XCTAssertEqual(map.action(forButtonNumber: 0), MouseAction.none)
        XCTAssertEqual(map.action(forButtonNumber: 1), MouseAction.none)
        XCTAssertEqual(map.action(forButtonNumber: 7), MouseAction.none)
        XCTAssertEqual(map.action(forButtonNumber: 2), .missionControl)
    }

    func testAllNoneIsInactive() {
        var map = MouseButtonMap.standard
        for button in MouseButton.allCases { map[button] = MouseAction.none }
        XCTAssertFalse(map.isActive)
    }

    func testStoredRoundTrip() {
        var map = MouseButtonMap.standard
        map[.middle] = .showDesktop
        map[.back] = MouseAction.none
        XCTAssertEqual(MouseButtonMap(stored: map.stored), map)
    }

    func testMissingOrUnknownStoredValuesFallBackToStandard() {
        XCTAssertEqual(MouseButtonMap(stored: nil), .off)
        XCTAssertFalse(MouseButtonMap(stored: nil).isActive)
        let map = MouseButtonMap(stored: ["back": "teleport", "middle": 42, "forward": "appExpose"])
        XCTAssertEqual(map[.back], .back)
        XCTAssertEqual(map[.middle], MouseAction.none)
        XCTAssertEqual(map[.forward], .appExpose)
    }

    // MARK: Gate

    func testMappedClickIsTakenWhole() {
        var gate = MouseButtonGate()
        let map = MouseButtonMap.standard
        XCTAssertEqual(gate.decide(.down, button: 3, map: map), .perform(.back))
        XCTAssertEqual(gate.decide(.dragged, button: 3, map: map), .swallow)
        XCTAssertEqual(gate.decide(.up, button: 3, map: map), .swallow)
        // And the next click is a fresh one.
        XCTAssertEqual(gate.decide(.up, button: 3, map: map), .pass)
    }

    func testUnmappedClickPassesWhole() {
        var gate = MouseButtonGate()
        let map = MouseButtonMap.standard
        XCTAssertEqual(gate.decide(.down, button: 2, map: map), .pass)
        XCTAssertEqual(gate.decide(.dragged, button: 2, map: map), .pass)
        XCTAssertEqual(gate.decide(.up, button: 2, map: map), .pass)
    }

    /// The press decides: remapping mid-click must not split one click between
    /// Lithe and an app.
    func testRemappingWhileHeldKeepsTheClickTogether() {
        var gate = MouseButtonGate()
        var map = MouseButtonMap.standard
        XCTAssertEqual(gate.decide(.down, button: 4, map: map), .perform(.forward))
        map[.forward] = MouseAction.none
        XCTAssertEqual(gate.decide(.up, button: 4, map: map), .swallow)

        XCTAssertEqual(gate.decide(.down, button: 2, map: map), .pass)
        map[.middle] = .missionControl
        XCTAssertEqual(gate.decide(.up, button: 2, map: map), .pass)
    }

    func testResetForgetsHeldButtons() {
        var gate = MouseButtonGate()
        let map = MouseButtonMap.standard
        _ = gate.decide(.down, button: 3, map: map)
        gate.reset()
        XCTAssertEqual(gate.decide(.up, button: 3, map: map), .pass)
    }
}
