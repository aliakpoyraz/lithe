import Foundation

/// The timing of the picture that explains the trackpad edges: a finger comes
/// down on one edge, slides out and back, lifts, and goes to the next, over and
/// over.
///
/// Out and back, so every edge ends as it began and the loop has no seam, and
/// so both directions are seen.
public struct EdgeTour: Equatable, Sendable {

    /// The picture at one moment.
    public struct Frame: Equatable, Sendable {
        public var edge: TrackpadEdge
        /// How far the finger has slid, and with it what the edge changes. 0 to 1.
        public var amount: Double
        /// 0 with the finger away, 1 with it down.
        public var touch: Double
        /// The on-screen indicator coming and going, the same way.
        public var indicator: Double
        /// Swells and fades at every tick felt under the finger.
        public var tick: Double

        /// The edge counts as slid along.
        public var isSliding: Bool { indicator > 0 }
    }

    /// Seconds for one edge.
    public static let perEdge = 3.4
    /// Ticks from one end of a slide to the other.
    public static let ticks = 6

    public let edges: [TrackpadEdge]

    /// - Parameter edges: those with something to show, in the order they are shown.
    public init(edges: [TrackpadEdge]) {
        self.edges = edges
    }

    public func frame(at time: Double) -> Frame? {
        guard let (edge, second) = place(at: time) else { return nil }
        let out = Self.ramp(second, 0.65, 1.6), back = Self.ramp(second, 1.95, 2.8)
        let amount = out - back
        // Ticks are felt while the finger moves, not while it rests on one.
        let isMoving = (out > 0 && out < 1) || (back > 0 && back < 1)
        let beat = abs(cos(.pi * amount * Double(Self.ticks)))
        return Frame(
            edge: edge,
            amount: amount,
            touch: Self.ramp(second, 0.3, 0.55) - Self.ramp(second, 2.9, 3.1),
            indicator: Self.ramp(second, 0.65, 0.85) - Self.ramp(second, 3.0, 3.25),
            tick: isMoving ? pow(beat, 6) * sin(.pi * amount).squareRoot() : 0
        )
    }

    /// The same without movement, for Reduce Motion: each edge at the far end of
    /// its slide.
    public func still(at time: Double) -> Frame? {
        place(at: time).map { Frame(edge: $0.edge, amount: 1, touch: 1, indicator: 1, tick: 0) }
    }

    private func place(at time: Double) -> (edge: TrackpadEdge, second: Double)? {
        guard !edges.isEmpty, time.isFinite else { return nil }
        let loop = Self.perEdge * Double(edges.count)
        let now = max(time, 0).truncatingRemainder(dividingBy: loop)
        let index = min(Int(now / Self.perEdge), edges.count - 1)
        return (edges[index], now - Double(index) * Self.perEdge)
    }

    /// From 0 to 1 between two moments, gently at both ends.
    private static func ramp(_ time: Double, _ from: Double, _ to: Double) -> Double {
        let part = min(max((time - from) / (to - from), 0), 1)
        return part * part * (3 - 2 * part)
    }
}
