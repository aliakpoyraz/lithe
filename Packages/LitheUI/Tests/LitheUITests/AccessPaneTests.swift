import XCTest
@testable import LitheUI

final class AccessPaneTests: XCTestCase {

    private func pane(_ major: Int, _ minor: Int, _ patch: Int = 0) -> AccessPane {
        AccessPane(OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: patch))
    }

    func testNameFollowsTheRelease() {
        XCTAssertEqual(pane(14, 0), .accessibility)
        XCTAssertEqual(pane(26, 4), .accessibility)
        XCTAssertEqual(pane(27, 0, 1), .deviceControl)
        XCTAssertEqual(pane(27, 2), .deviceControl)
        XCTAssertEqual(pane(27, 3), .protectionOverride)
        XCTAssertEqual(pane(28, 0), .protectionOverride)
    }

    func testOnlyTheSplitPageHasAPartialGrant() {
        XCTAssertEqual(AccessPane.allCases.filter(\.allowsPartialGrant), [.protectionOverride])
    }

    func testEveryPageHasSteps() {
        for pane in AccessPane.allCases {
            XCTAssertGreaterThanOrEqual(pane.steps.count, 2)
        }
    }
}
