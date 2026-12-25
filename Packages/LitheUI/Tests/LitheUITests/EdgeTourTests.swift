import XCTest
@testable import LitheUI

final class EdgeTourTests: XCTestCase {

    private let tour = EdgeTour(edges: [.top, .left, .right, .bottom])
    private var loop: Double { EdgeTour.perEdge * 4 }

    private func moments() -> [(Double, EdgeTour.Frame)] {
        stride(from: 0, to: loop, by: 1 / 60).compactMap { time in tour.frame(at: time).map { (time, $0) } }
    }

    func testEveryEdgeHasItsTurnInOrder() {
        var seen: [TrackpadEdge] = []
        for (_, frame) in moments() where seen.last != frame.edge { seen.append(frame.edge) }
        XCTAssertEqual(seen, [.top, .left, .right, .bottom])
    }

    func testEachEdgeStartsAndEndsWithNothingOnTheTrackpad() throws {
        for index in 0..<4 {
            for time in [Double(index) * EdgeTour.perEdge + 0.001, Double(index + 1) * EdgeTour.perEdge - 0.001] {
                let frame = try XCTUnwrap(tour.frame(at: time))
                XCTAssertEqual([frame.amount, frame.touch, frame.indicator, frame.tick], [0, 0, 0, 0])
            }
        }
    }

    func testTheLoopRepeats() throws {
        let first = try XCTUnwrap(tour.frame(at: 1.2)), again = try XCTUnwrap(tour.frame(at: 1.2 + loop * 50))
        XCTAssertEqual(first.edge, again.edge)
        XCTAssertEqual(first.amount, again.amount, accuracy: 1e-6)
    }

    func testNothingMovesWithoutAFingerDown() {
        var peak = 0.0
        for (time, frame) in moments() {
            for value in [frame.amount, frame.touch, frame.indicator, frame.tick] {
                XCTAssertTrue((0...1).contains(value), "\(value) at \(time)")
            }
            if frame.amount > 0 { XCTAssertEqual(frame.touch, 1, accuracy: 1e-9, "at \(time)") }
            peak = max(peak, frame.amount)
        }
        XCTAssertEqual(peak, 1, accuracy: 1e-9)
    }

    func testMovementIsSmooth() {
        let all = moments()
        for (before, after) in zip(all, all.dropFirst()) {
            XCTAssertLessThan(abs(after.1.amount - before.1.amount), 0.04, "at \(after.0)")
        }
    }

    func testWithoutMovementEachEdgeIsShownSlid() {
        XCTAssertEqual(tour.still(at: 0.1), EdgeTour.Frame(edge: .top, amount: 1, touch: 1, indicator: 1, tick: 0))
        XCTAssertEqual(tour.still(at: EdgeTour.perEdge * 2.5)?.edge, .right)
    }

    func testNoEdgesNoPicture() {
        XCTAssertNil(EdgeTour(edges: []).frame(at: 1))
        XCTAssertNil(tour.frame(at: .nan))
    }
}
