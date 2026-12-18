import XCTest
@testable import LitheUI

final class VirtualHiDPITests: XCTestCase {

    private typealias Size = VirtualHiDPI.Size

    private func size(_ width: Int, _ height: Int) -> Size { Size(width: width, height: height) }

    // MARK: Known panels

    /// The case the feature exists for: a 1440p monitor macOS offers no
    /// "looks like 1080p" HiDPI mode on.
    func testQHDPanelOffersTheFamiliarSizes() {
        XCTAssertEqual(
            VirtualHiDPI.candidates(forPanel: size(2560, 1440)),
            [size(2560, 1440), size(2304, 1296), size(2048, 1152),
             size(1920, 1080), size(1600, 900), size(1280, 720)]
        )
    }

    func testSixteenByTenPanelStaysOnItsRatio() {
        let result = VirtualHiDPI.candidates(forPanel: size(1920, 1200))
        XCTAssertEqual(result.first, size(1920, 1200))
        XCTAssertTrue(result.contains(size(1440, 900)))
        XCTAssertEqual(result.last, size(960, 600))
    }

    func testUltrawidePanel() {
        let result = VirtualHiDPI.candidates(forPanel: size(3440, 1440))
        XCTAssertEqual(result.first, size(3440, 1440))
        XCTAssertTrue(result.contains(size(2580, 1080)))
        XCTAssertEqual(result.last, size(1720, 720))
    }

    /// 5120 × 1440 at its own size would need a 10240-wide backing store.
    func testSuperUltrawideIsCappedByTheBackingStore() {
        let result = VirtualHiDPI.candidates(forPanel: size(5120, 1440))
        XCTAssertEqual(result.first, size(3840, 1080))
        for candidate in result {
            XCTAssertLessThanOrEqual(candidate.backing.width, VirtualHiDPI.maxBacking.width)
        }
    }

    /// 1366 × 768 reduces to 683 : 384 — no lattice to step along.
    func testCoarseRatioFallsBackToRounding() {
        let panel = size(1366, 768)
        let result = VirtualHiDPI.candidates(forPanel: panel)
        XCTAssertEqual(result.first, panel)
        XCTAssertGreaterThan(result.count, 2)
    }

    // MARK: Invariants

    private let panels: [Size] = [
        Size(width: 1280, height: 720), Size(width: 1366, height: 768),
        Size(width: 1600, height: 900), Size(width: 1680, height: 1050),
        Size(width: 1920, height: 1080), Size(width: 1920, height: 1200),
        Size(width: 2560, height: 1080), Size(width: 2560, height: 1440),
        Size(width: 2560, height: 1600), Size(width: 2560, height: 2880),
        Size(width: 3440, height: 1440), Size(width: 3840, height: 1600),
        Size(width: 3840, height: 2160), Size(width: 5120, height: 1440),
        Size(width: 1280, height: 1024),
    ]

    /// A candidate off the panel's ratio would be letterboxed by the mirror.
    func testEveryCandidateKeepsThePanelRatio() {
        for panel in panels {
            let ratio = Double(panel.width) / Double(panel.height)
            for candidate in VirtualHiDPI.candidates(forPanel: panel) {
                let candidateRatio = Double(candidate.width) / Double(candidate.height)
                XCTAssertEqual(candidateRatio, ratio, accuracy: ratio * 0.01, "\(candidate) on \(panel)")
            }
        }
    }

    func testEveryCandidateFitsAndHalvesCleanly() {
        for panel in panels {
            let result = VirtualHiDPI.candidates(forPanel: panel)
            XCTAssertFalse(result.isEmpty, "\(panel)")
            XCTAssertEqual(Set(result).count, result.count, "duplicates for \(panel)")
            for candidate in result {
                XCTAssertLessThanOrEqual(candidate.width, panel.width, "\(candidate) on \(panel)")
                XCTAssertLessThanOrEqual(candidate.height, panel.height, "\(candidate) on \(panel)")
                XCTAssertGreaterThanOrEqual(candidate.width, VirtualHiDPI.minimum.width)
                XCTAssertGreaterThanOrEqual(candidate.height, VirtualHiDPI.minimum.height)
                XCTAssertLessThanOrEqual(candidate.backing.width, VirtualHiDPI.maxBacking.width)
                XCTAssertLessThanOrEqual(candidate.backing.height, VirtualHiDPI.maxBacking.height)
                XCTAssertTrue(candidate.width.isMultiple(of: 2), "\(candidate)")
                XCTAssertTrue(candidate.height.isMultiple(of: 2), "\(candidate)")
            }
        }
    }

    func testLargestFirst() {
        for panel in panels {
            let widths = VirtualHiDPI.candidates(forPanel: panel).map(\.width)
            XCTAssertEqual(widths, widths.sorted(by: >), "\(panel)")
        }
    }

    func testNoPanelNoCandidates() {
        XCTAssertEqual(VirtualHiDPI.candidates(forPanel: size(0, 0)), [])
        XCTAssertEqual(VirtualHiDPI.candidates(forPanel: size(2560, 0)), [])
    }

    func testBackingIsTwiceTheDesktop() {
        XCTAssertEqual(size(1920, 1080).backing, size(3840, 2160))
    }

    // MARK: Already offered

    func testSizesMacOSAlreadyOffersAreLeftOut() {
        let candidates = VirtualHiDPI.candidates(forPanel: size(2560, 1440))
        let offered: Set<Size> = [size(1280, 720), size(1920, 1080)]
        let missing = VirtualHiDPI.missing(from: candidates, offered: offered)
        XCTAssertFalse(missing.contains(size(1920, 1080)))
        XCTAssertFalse(missing.contains(size(1280, 720)))
        XCTAssertEqual(missing.count, candidates.count - 2)
    }

    /// Everything offered already: the feature reads "not needed".
    func testNothingMissingWhenEverythingIsOffered() {
        let candidates = VirtualHiDPI.candidates(forPanel: size(2560, 1440))
        XCTAssertTrue(VirtualHiDPI.missing(from: candidates, offered: Set(candidates)).isEmpty)
    }

    // MARK: Identity

    func testSerialIsStableAndDistinct() {
        let a = "37D8832A-2D66-02CA-B9F7-8F30A301B230"
        let b = "37D8832A-2D66-02CA-B9F7-8F30A301B231"
        XCTAssertEqual(VirtualHiDPI.stableSerial(for: a), VirtualHiDPI.stableSerial(for: a))
        XCTAssertNotEqual(VirtualHiDPI.stableSerial(for: a), VirtualHiDPI.stableSerial(for: b))
        XCTAssertNotEqual(VirtualHiDPI.stableSerial(for: a), 0)
        // FNV-1a reference value, so a change of algorithm (and with it every
        // remembered virtual display arrangement) does not slip through.
        XCTAssertEqual(VirtualHiDPI.stableSerial(for: "a"), 0xE40C_292C)
    }
}
