import XCTest
@testable import LitheUI

final class EdgeSlideTests: XCTestCase {

    private let width = 125.0
    private let height = 77.0

    private func engine(_ edges: Set<TrackpadEdge> = Set(TrackpadEdge.allCases)) -> EdgeSlide { EdgeSlide(edges: edges) }

    /// Plays one finger through the points, 8 ms apart, and lifts it.
    private func play(
        _ points: [(Double, Double)], on engine: inout EdgeSlide, spacing: Double = 0.008, lift: Bool = true
    ) -> [EdgeSlide.Output] {
        var out: [EdgeSlide.Output] = []
        for (index, point) in points.enumerated() {
            let touch = EdgeTouch(id: 1, x: point.0, y: point.1)
            if let o = engine.frame([touch], width: width, height: height, at: Double(index) * spacing) { out.append(o) }
        }
        if lift, let o = engine.frame([], width: width, height: height, at: 99) { out.append(o) }
        return out
    }

    private func line(_ from: (Double, Double), _ to: (Double, Double), _ count: Int = 20) -> [(Double, Double)] {
        (0...count).map { step in
            let t = Double(step) / Double(count)
            return (from.0 + (to.0 - from.0) * t, from.1 + (to.1 - from.1) * t)
        }
    }

    private func distance(_ out: [EdgeSlide.Output]) -> Double {
        out.reduce(0) { if case .moved(_, let d) = $1 { $0 + d } else { $0 } }
    }

    // MARK: Slides

    func testEachEdgeIsRecognisedAlongItself() {
        let slides: [(TrackpadEdge, (Double, Double), (Double, Double))] = [
            (.top, (40, 74), (80, 74)), (.bottom, (40, 3), (80, 3)),
            (.left, (3, 20), (3, 60)), (.right, (122, 20), (122, 60)),
        ]
        for (edge, from, to) in slides {
            var engine = engine()
            let out = play(line(from, to), on: &engine)
            XCTAssertEqual(out.first, .began(edge))
            XCTAssertEqual(out.last, .ended(edge))
            XCTAssertGreaterThan(distance(out), 30)
        }
    }

    func testLeftAndDownAreNegative() {
        var first = engine()
        XCTAssertLessThan(distance(play(line((80, 74), (40, 74)), on: &first)), -30)
        var second = engine()
        XCTAssertLessThan(distance(play(line((3, 60), (3, 20)), on: &second)), -30)
    }

    func testAFingerMayWanderOnceTheSlideHasBegun() {
        var engine = engine()
        let out = play(line((40, 74), (60, 74)) + line((60, 74), (90, 40)), on: &engine)
        XCTAssertEqual(out.last, .ended(.top))
        XCTAssertEqual(distance(out), 46, accuracy: 1)
    }

    // MARK: Not slides

    func testAStrokeThatOnlyPassesTheEdgeIsPointing() {
        var engine = engine()
        XCTAssertEqual(play(line((60, 40), (60, 76)) + line((60, 76), (100, 76)), on: &engine), [])
    }

    func testLeavingTheEdgeInwardsIsPointing() {
        var engine = engine()
        XCTAssertEqual(play(line((60, 75), (62, 30)), on: &engine), [])
        XCTAssertEqual(play(line((60, 75), (75, 60)), on: &engine), [])
    }

    func testARestingThumbNeverStartsASlide() {
        var engine = engine()
        let resting = Array(repeating: (60.0, 3.0), count: 100)
        XCTAssertEqual(play(resting + line((60, 3), (90, 3)), on: &engine, spacing: 0.01), [])
    }

    func testATapDoesNothing() {
        var engine = engine()
        XCTAssertEqual(play([(60, 75), (60.5, 75), (60.4, 75.1)], on: &engine), [])
    }

    func testInACornerTheDirectionDecides() {
        var engine = engine()
        XCTAssertEqual(play(line((3, 75), (60, 75)), on: &engine).first, .began(.top))
        XCTAssertEqual(play(line((3, 75), (3, 20)), on: &engine).first, .began(.left))
        XCTAssertEqual(play(line((3, 75), (40, 38)), on: &engine), [])
    }

    /// Where fingers really went, on a 14-inch MacBook Pro, when the edges were
    /// tried for the first time. The first cut of the rules missed half of them.
    func testStrokesFromARealTrackpad() {
        let meant: [(TrackpadEdge, (Double, Double), (Double, Double))] = [
            (.left, (3, 65), (4, 17)), (.left, (7, 11), (12, 58)), (.left, (0, 6), (0, 44)),
            (.left, (10, 54), (0, 33)),
            (.right, (123, 10), (124, 56)), (.right, (124, 11), (122, 56)), (.right, (119, 66), (112, 9)),
            (.right, (125, 13), (121, 76)), (.right, (122, 69), (115, 36)), (.right, (125, 74), (124, 25)),
            (.right, (123, 67), (116, 29)),
            (.top, (13, 73), (63, 73)), (.top, (75, 68), (23, 72)), (.top, (105, 74), (33, 75)),
            (.top, (18, 67), (81, 68)),
            (.bottom, (18, 0), (67, 3)),
        ]
        for (edge, from, to) in meant {
            var engine = engine()
            XCTAssertEqual(play(line(from, to, 60), on: &engine).first, .began(edge), "\(from) to \(to)")
        }
        let pointing: [((Double, Double), (Double, Double))] = [
            ((8, 55), (105, 62)), ((109, 62), (86, 24)), ((103, 13), (107, 43)),
            ((23, 61), (60, 60)), ((21, 73), (22, 17)),
        ]
        for (from, to) in pointing {
            var engine = engine()
            XCTAssertEqual(play(line(from, to, 60), on: &engine), [], "\(from) to \(to)")
        }
    }

    func testAnEdgeWithoutAJobIsLeftAlone() {
        var engine = engine([.left])
        XCTAssertEqual(play(line((40, 74), (80, 74)), on: &engine), [])
    }

    func testTwoFingersAreScrolling() {
        var engine = engine()
        for step in 0..<30 {
            let x = 40 + Double(step)
            let touches = [EdgeTouch(id: 1, x: x, y: 74), EdgeTouch(id: 2, x: x + 20, y: 74)]
            XCTAssertNil(engine.frame(touches, width: width, height: height, at: Double(step) * 0.008))
        }
        // One finger left over from a scroll is not a slide either.
        XCTAssertEqual(play(line((70, 74), (100, 74)), on: &engine), [])
    }

    func testASecondFingerEndsTheSlideUntilAllAreLifted() {
        var engine = engine()
        _ = play(line((40, 74), (60, 74)), on: &engine, lift: false)
        XCTAssertEqual(engine.sliding, .top)
        let both = [EdgeTouch(id: 1, x: 61, y: 74), EdgeTouch(id: 2, x: 30, y: 30)]
        XCTAssertEqual(engine.frame(both, width: width, height: height, at: 1), .ended(.top))
        XCTAssertNil(engine.frame([EdgeTouch(id: 1, x: 80, y: 74)], width: width, height: height, at: 1.1))
        XCTAssertNil(engine.frame([], width: width, height: height, at: 1.2))
        XCTAssertEqual(play(line((40, 74), (60, 74)), on: &engine).first, .began(.top))
    }

    func testResetEndsWhatIsGoing() {
        var engine = engine()
        _ = play(line((40, 74), (60, 74)), on: &engine, lift: false)
        XCTAssertEqual(engine.reset(), .ended(.top))
        XCTAssertNil(engine.reset())
    }

    // MARK: Level

    func testALevelMovesWithTheFingerAndTicks() {
        var level = EdgeLevel(50)
        XCTAssertNil(level.move(0.6))
        XCTAssertEqual(level.value, 51, accuracy: 0.001)
        XCTAssertEqual(level.move(3), .step)
        XCTAssertEqual(level.move(200), .end)
        XCTAssertEqual(level.value, 100)
        XCTAssertNil(level.move(5))
    }

    func testBrightnessStopsAtBothEndsUnlessTheSlideStartsThere() {
        let full = -33.0...160.0
        var level = EdgeLevel(40, in: full)
        _ = level.move(-500)
        XCTAssertEqual(level.value, 0)
        _ = level.move(500)
        XCTAssertEqual(level.value, 100)
        var dark = EdgeLevel(0, in: full)
        _ = dark.move(-500)
        XCTAssertEqual(dark.value, -33)
        var bright = EdgeLevel(100, in: full)
        _ = bright.move(500)
        XCTAssertEqual(bright.value, 160)
    }

    // MARK: Counters

    func testSkippingRepeatsAndTurnsRoundAtOnce() {
        var counter = EdgeCounter.seek
        XCTAssertEqual(counter.move(6), 0)
        XCTAssertEqual(counter.move(2), 1)
        XCTAssertEqual(counter.move(14), 2)
        XCTAssertEqual(counter.move(-7), -1)
    }

    func testTheTrackChangesOncePerSlide() {
        var counter = EdgeCounter.track
        XCTAssertEqual(counter.move(10), 0)
        XCTAssertEqual(counter.move(40), 1)
        XCTAssertEqual(counter.move(60), 0)
        XCTAssertEqual(counter.move(-60), 0)
    }

    // MARK: Tabs

    func testOneTabForEachStretchOfFinger() {
        var counter = EdgeCounter.tabs
        XCTAssertEqual(counter.move(8), 0)
        XCTAssertEqual(counter.move(1.5), 1)
        XCTAssertEqual(counter.move(20), 2)
        XCTAssertEqual(counter.move(-9), -1)
    }

    func testTheKeysOfEachBrowser() {
        XCTAssertEqual(TabKeys(browser: "com.google.Chrome"), .sideways)
        XCTAssertEqual(TabKeys(browser: "org.mozilla.firefox"), .sideways)
        XCTAssertEqual(TabKeys(browser: "com.apple.Safari"), .controlTab)
        XCTAssertEqual(TabKeys(browser: "com.apple.SafariTechnologyPreview"), .controlTab)
        XCTAssertEqual(TabKeys(browser: "company.thebrowser.Browser"), .downwards)
        for keys in [TabKeys.sideways, .downwards] {
            XCTAssertNotEqual(keys.press(forward: true).key, keys.press(forward: false).key)
        }
        XCTAssertEqual(TabKeys.controlTab.press(forward: false).flags, [.maskControl, .maskShift])
    }

    /// Settings saved before there were tabs, and the standard ones, stay as
    /// they were: tabs only go where somebody puts them.
    func testTabsAreNobodysDefault() {
        XCTAssertFalse(TrackpadEdge.allCases.contains { EdgeMap.standard[$0] == .tabs })
        var map = EdgeMap(stored: ["left": "keyboardLight", "right": "volume"])
        XCTAssertEqual(map[.top], .brightness)
        map[.bottom] = .tabs
        XCTAssertEqual(EdgeMap(stored: map.stored), map)
    }

    // MARK: Playback

    func testSkippingCountsFromWherePlaybackIsNow() throws {
        let start = Date(timeIntervalSince1970: 1000)
        let playing = try XCTUnwrap(PlaybackPosition(elapsed: 60, duration: 300, rate: 1, at: start))
        XCTAssertEqual(playing.target(skipping: 10, now: start.addingTimeInterval(20)), 90)
        XCTAssertEqual(playing.target(skipping: -500, now: start), 0)
        XCTAssertEqual(playing.target(skipping: 500, now: start), 299)
        let paused = try XCTUnwrap(PlaybackPosition(elapsed: 60, duration: 300, rate: 0, at: start))
        XCTAssertEqual(paused.target(skipping: 5, now: start.addingTimeInterval(500)), 65)
        XCTAssertNil(PlaybackPosition(elapsed: 10, duration: 0, rate: 1, at: start))
        XCTAssertNil(PlaybackPosition(elapsed: 10, duration: .infinity, rate: 1, at: start))
    }

    func testTheClock() {
        XCTAssertEqual(PlaybackPosition.clock(65.9), "1:05")
        XCTAssertEqual(PlaybackPosition.clock(3845), "1:04:05")
    }

    // MARK: Map

    func testTheMapSurvivesStorageAndBadValues() {
        var map = EdgeMap.standard
        map[.right] = .track
        map[.bottom] = .none
        XCTAssertEqual(EdgeMap(stored: map.stored), map)
        XCTAssertEqual(EdgeMap(stored: nil), .standard)
        XCTAssertEqual(EdgeMap(stored: ["top": "teleport", "left": 4]), .standard)
        XCTAssertTrue(SettingsArchive.travels("trackpad.edges"))
    }
}
