import XCTest
@testable import NetworkKit

/// The bypass list decides what never goes through the proxy. A default added
/// after 1.0.0 has to reach people who already have a saved list, once, without
/// overriding what they removed or reordering what they wrote.
final class BypassSettingsTests: XCTestCase {

    private let bridge = "*.claudeusercontent.com"

    func testFreshSettingsCarryEveryDefault() {
        let settings = AppSettings()
        XCTAssertTrue(settings.bypassDomains.contains(bridge))
        XCTAssertEqual(settings.bypassDefaultsRevision, AppSettings.currentBypassRevision)
    }

    /// A file written by 1.0.0: its own list, no revision key.
    func testSavedListFromFirstReleaseGetsTheNewDefault() throws {
        let json = #"{"bypassDomains":["localhost","*.local","intranet.example"]}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        XCTAssertEqual(settings.bypassDomains, ["localhost", "*.local", "intranet.example", bridge])
        XCTAssertEqual(settings.bypassDefaultsRevision, AppSettings.currentBypassRevision)
    }

    /// Already there, by hand: not added twice.
    func testExistingEntryIsNotDuplicated() throws {
        let json = #"{"bypassDomains":["*.claudeusercontent.com","localhost"]}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        XCTAssertEqual(settings.bypassDomains, [bridge, "localhost"])
    }

    /// Removed after the migration: it stays removed.
    func testRemovedEntryDoesNotComeBack() throws {
        let json = #"{"bypassDomains":["localhost"],"bypassDefaultsRevision":1}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        XCTAssertEqual(settings.bypassDomains, ["localhost"])
    }

    /// Round trip keeps the revision, so the next launch does not migrate again.
    func testRevisionSurvivesEncoding() throws {
        var settings = AppSettings()
        settings.bypassDomains = ["localhost"]
        let data = try JSONEncoder().encode(settings)
        let back = try JSONDecoder().decode(AppSettings.self, from: data)
        XCTAssertEqual(back.bypassDomains, ["localhost"])
    }

    /// curl, Node and Go read `.host`, not `*.host`.
    func testNoProxyValueUsesLeadingDot() {
        let value = SystemProxyController.noProxyValue(["localhost", "*.local", bridge, "169.254/16"])
        XCTAssertEqual(value, "localhost,.local,.claudeusercontent.com,169.254/16")
    }
}
