import XCTest
@testable import LitheUI

final class CarryOverTests: XCTestCase {

    // MARK: Preferences

    func testMissingKeysAreFilledFromTheSource() {
        let source = CarryOver.PreferenceSource(values: ["language": "tr", "smoothScrollEnabled": true])
        let result = CarryOver.preferences(from: [source], existing: [])
        XCTAssertEqual(result["language"] as? String, "tr")
        XCTAssertEqual(result["smoothScrollEnabled"] as? Bool, true)
    }

    func testExistingKeysAreNeverOverwritten() {
        let source = CarryOver.PreferenceSource(values: ["language": "tr", "showHiddenModes": true])
        let result = CarryOver.preferences(from: [source], existing: ["language"])
        XCTAssertNil(result["language"])
        XCTAssertEqual(result["showHiddenModes"] as? Bool, true)
    }

    func testFirstSourceWins() {
        let newer = CarryOver.PreferenceSource(values: ["language": "en"])
        let older = CarryOver.PreferenceSource(values: ["language": "tr", "persistModeChanges": false])
        let result = CarryOver.preferences(from: [newer, older], existing: [])
        XCTAssertEqual(result["language"] as? String, "en")
        XCTAssertEqual(result["persistModeChanges"] as? Bool, false)
    }

    func testOnlyListedKeysTravelFromARestrictedSource() {
        let older = CarryOver.PreferenceSource(
            values: ["language": "tr", "somethingStale": 1],
            keys: ["language"]
        )
        let result = CarryOver.preferences(from: [older], existing: [])
        XCTAssertEqual(Set(result.keys), ["language"])
    }

    func testExcludedKeysNeverTravel() {
        let source = CarryOver.PreferenceSource(values: ["doneMarker": true, "language": "tr"])
        let result = CarryOver.preferences(from: [source], existing: [], excluded: ["doneMarker"])
        XCTAssertEqual(Set(result.keys), ["language"])
    }

    // MARK: Files

    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("CarryOverTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func write(_ text: String, to relative: String, in folder: URL) throws {
        let url = folder.appendingPathComponent(relative)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try Data(text.utf8).write(to: url)
    }

    private func read(_ relative: String, in folder: URL) -> String? {
        (try? Data(contentsOf: folder.appendingPathComponent(relative))).map { String(decoding: $0, as: UTF8.self) }
    }

    func testFilesAreCopiedWithTheirFolders() throws {
        let old = root.appendingPathComponent("Old")
        let new = root.appendingPathComponent("New")
        try write("profiles", to: "profiles.json", in: old)
        try write("record", to: "Nested/record.json", in: old)

        let report = CarryOver.copyFiles(from: old, to: new)

        XCTAssertEqual(report.copied, ["Nested/record.json", "profiles.json"])
        XCTAssertTrue(report.kept.isEmpty)
        XCTAssertTrue(report.failed.isEmpty)
        XCTAssertEqual(read("profiles.json", in: new), "profiles")
        XCTAssertEqual(read("Nested/record.json", in: new), "record")
    }

    func testNewerFilesAreKept() throws {
        let old = root.appendingPathComponent("Old")
        let new = root.appendingPathComponent("New")
        try write("old rules", to: "config.json", in: old)
        try write("new rules", to: "config.json", in: new)

        let report = CarryOver.copyFiles(from: old, to: new)

        XCTAssertEqual(report.kept, ["config.json"])
        XCTAssertTrue(report.copied.isEmpty)
        XCTAssertEqual(read("config.json", in: new), "new rules")
    }

    func testTheSourceIsLeftUntouched() throws {
        let old = root.appendingPathComponent("Old")
        let new = root.appendingPathComponent("New")
        try write("profiles", to: "profiles.json", in: old)

        _ = CarryOver.copyFiles(from: old, to: new)

        XCTAssertEqual(read("profiles.json", in: old), "profiles")
    }

    func testAMissingSourceCarriesNothing() {
        let report = CarryOver.copyFiles(
            from: root.appendingPathComponent("Nowhere"),
            to: root.appendingPathComponent("New")
        )
        XCTAssertEqual(report, CarryOver.FileReport())
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("New").path))
    }

    func testTwoSourcesShareOneDestination() throws {
        let first = root.appendingPathComponent("First")
        let second = root.appendingPathComponent("Second")
        let new = root.appendingPathComponent("New")
        try write("profiles", to: "profiles.json", in: first)
        try write("record", to: "Watch/record.json", in: second)
        try write("rules", to: "config.json", in: second)

        _ = CarryOver.copyFiles(from: first, to: new)
        _ = CarryOver.copyFiles(from: second, to: new.appendingPathComponent("Sub"))

        XCTAssertEqual(read("profiles.json", in: new), "profiles")
        XCTAssertEqual(read("Sub/Watch/record.json", in: new), "record")
        XCTAssertEqual(read("Sub/config.json", in: new), "rules")
    }

    func testRunningTwiceChangesNothing() throws {
        let old = root.appendingPathComponent("Old")
        let new = root.appendingPathComponent("New")
        try write("profiles", to: "profiles.json", in: old)

        _ = CarryOver.copyFiles(from: old, to: new)
        try write("edited", to: "profiles.json", in: new)
        let again = CarryOver.copyFiles(from: old, to: new)

        XCTAssertEqual(again.kept, ["profiles.json"])
        XCTAssertEqual(read("profiles.json", in: new), "edited")
    }
}
