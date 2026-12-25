import Foundation

/// An edge of the trackpad a finger can slide along.
public enum TrackpadEdge: String, CaseIterable, Codable, Identifiable, Sendable {
    case top, left, right, bottom

    public var id: String { rawValue }

    /// Slid from side to side rather than up and down.
    public var isHorizontal: Bool { self == .top || self == .bottom }
}

/// What sliding along an edge does.
public enum EdgeJob: String, CaseIterable, Codable, Identifiable, Sendable {
    case none
    /// The display under the pointer.
    case brightness
    case volume
    case keyboardLight
    /// Back and forward in what is playing, a few seconds at a time.
    case seek
    /// The previous or the next track, once per slide.
    case track
    /// Along the tabs of the browser in front.
    case tabs

    public var id: String { rawValue }
}

/// Which edge does what.
public struct EdgeMap: Equatable, Sendable {

    private var jobs: [TrackpadEdge: EdgeJob]

    public static let standard = EdgeMap(jobs: [
        .top: .brightness, .left: .volume, .right: .keyboardLight, .bottom: .seek,
    ])

    private init(jobs: [TrackpadEdge: EdgeJob]) { self.jobs = jobs }

    /// Unknown and missing values fall back to the standard ones.
    public init(stored: [String: Any]?) {
        self = .standard
        for edge in TrackpadEdge.allCases {
            if let job = (stored?[edge.rawValue] as? String).flatMap(EdgeJob.init(rawValue:)) { jobs[edge] = job }
        }
    }

    public var stored: [String: String] {
        Dictionary(uniqueKeysWithValues: TrackpadEdge.allCases.map { ($0.rawValue, self[$0].rawValue) })
    }

    public subscript(edge: TrackpadEdge) -> EdgeJob {
        get { jobs[edge] ?? .none }
        set { jobs[edge] = newValue }
    }

    public var isActive: Bool { TrackpadEdge.allCases.contains { self[$0] != .none } }

    public func contains(_ job: EdgeJob) -> Bool { TrackpadEdge.allCases.contains { self[$0] == job } }
}

/// One finger on the trackpad, in millimetres from its bottom left corner.
public struct EdgeTouch: Equatable, Sendable {
    public var id: Int32
    public var x: Double
    public var y: Double

    public init(id: Int32, x: Double, y: Double) {
        self.id = id
        self.x = x
        self.y = y
    }
}

/// Tells a finger sliding along an edge from everything else a trackpad is used
/// for.
///
/// The edges are also where pointing runs out of room, where a thumb rests and
/// where a palm lands, so three things have to be true. The finger comes down
/// at the edge rather than arriving there. It is the only one. And it sets off
/// along the edge soon after landing. In a corner, which belongs to two edges,
/// the way it sets off says which one is meant. After that it may wander:
/// nobody watches their finger while looking at a slider.
///
/// Anything else is left alone until every finger has been lifted.
public struct EdgeSlide: Sendable {

    public enum Output: Equatable, Sendable {
        case began(TrackpadEdge)
        /// Millimetres since the last one; right and up are positive.
        case moved(TrackpadEdge, Double)
        case ended(TrackpadEdge)
    }

    /// How deep the strip along each edge is. A fingertip aimed at the very edge
    /// is felt up to a centimetre in.
    static let band = 10.0
    /// How far along the edge makes it a slide.
    static let start = 4.0
    /// A finger that has not set off by then is resting.
    static let patience = 0.7
    /// How much more along the edge than away from it.
    static let straightness = 1.5

    private enum State: Equatable {
        case idle
        /// At one edge, or at two in a corner.
        case landed([TrackpadEdge], EdgeTouch, at: Double)
        case sliding(TrackpadEdge, id: Int32, along: Double)
        /// Not ours, until every finger is up.
        case ignored
    }

    private var state = State.idle
    /// The edges that have a job. Changing it ends nothing already going.
    public var edges: Set<TrackpadEdge>

    public init(edges: Set<TrackpadEdge>) { self.edges = edges }

    /// The edge being slid along right now. Kept beside the state rather than read
    /// out of it: the compiler in Xcode 26 crashes while optimising the latter.
    public private(set) var sliding: TrackpadEdge?

    /// - Parameters:
    ///   - touches: every finger that is down.
    ///   - time: seconds, on any clock that only goes forward.
    public mutating func frame(_ touches: [EdgeTouch], width: Double, height: Double, at time: Double) -> Output? {
        guard let touch = touches.first else { return reset() }
        guard touches.count == 1 else { return giveUp() }

        switch state {
        case .ignored:
            return nil

        case .idle:
            let near = TrackpadEdge.allCases.filter {
                edges.contains($0) && depth(of: touch, from: $0, width: width, height: height) <= Self.band
            }
            state = near.isEmpty ? .ignored : .landed(near, touch, at: time)
            return nil

        case .landed(let near, let first, let landed):
            guard touch.id == first.id, time - landed <= Self.patience else { return giveUp() }
            guard hypot(touch.x - first.x, touch.y - first.y) >= Self.start else { return nil }
            let meant = near.first { edge in
                abs(along(touch, edge) - along(first, edge))
                    > abs(across(touch, edge) - across(first, edge)) * Self.straightness
            }
            guard let meant else { return giveUp() }
            state = .sliding(meant, id: touch.id, along: along(touch, meant))
            sliding = meant
            return .began(meant)

        case .sliding(let edge, let id, let last):
            guard touch.id == id else { return giveUp() }
            let now = along(touch, edge)
            guard now != last else { return nil }
            state = .sliding(edge, id: id, along: now)
            return .moved(edge, now - last)
        }
    }

    /// Stops whatever is going on; the fingers that are down no longer count.
    @discardableResult
    public mutating func giveUp() -> Output? { end(as: .ignored) }

    /// Nothing is down any more, or the trackpad itself went away.
    @discardableResult
    public mutating func reset() -> Output? { end(as: .idle) }

    private mutating func end(as next: State) -> Output? {
        let edge = sliding
        sliding = nil
        state = next
        return edge.map(Output.ended)
    }

    // MARK: Geometry

    private func along(_ touch: EdgeTouch, _ edge: TrackpadEdge) -> Double { edge.isHorizontal ? touch.x : touch.y }
    private func across(_ touch: EdgeTouch, _ edge: TrackpadEdge) -> Double { edge.isHorizontal ? touch.y : touch.x }

    private func depth(of touch: EdgeTouch, from edge: TrackpadEdge, width: Double, height: Double) -> Double {
        switch edge {
        case .top: height - touch.y
        case .bottom: touch.y
        case .left: touch.x
        case .right: width - touch.x
        }
    }
}

/// A level being slid, and the ticks felt on the way.
///
/// The slide stops at the ends of the plain scale. Brightness goes on past both
/// of them — darker than the backlight, brighter than 100 — but only for a slide
/// that sets off from the end: a long stroke must not leave the screen black.
public struct EdgeLevel: Equatable, Sendable {

    public enum Tick: Equatable, Sendable {
        case step
        case end
    }

    /// This much finger for a tenth of the scale.
    public static let millimetresPerTenth = 6.0

    public private(set) var value: Double
    public let range: ClosedRange<Double>

    /// - Parameters:
    ///   - value: where the level is now, 0...100 on the plain scale.
    ///   - full: everything it can be set to.
    public init(_ value: Double, in full: ClosedRange<Double> = 0...100) {
        let lower = value > 0.5 ? max(0, full.lowerBound) : full.lowerBound
        let upper = value < 99.5 ? min(100, full.upperBound) : full.upperBound
        range = min(lower, value)...max(upper, value)
        self.value = value
    }

    /// Returns what should be felt, if anything.
    public mutating func move(_ millimetres: Double) -> Tick? {
        let old = value
        let wanted = value + millimetres / Self.millimetresPerTenth * 10
        value = min(max(wanted, range.lowerBound), range.upperBound)
        guard value != old else { return nil }
        if value == range.lowerBound || value == range.upperBound { return .end }
        return Self.step(old) != Self.step(value) ? .step : nil
    }

    /// A tick every five.
    private static func step(_ value: Double) -> Int { Int((value / 5).rounded(.down)) }
}

/// A slide that is counted in presses rather than set to a level.
public struct EdgeCounter: Equatable, Sendable {

    private let every: Double
    private let once: Bool
    private var travelled = 0.0
    private var isDone = false

    /// Skipping: once for each stretch of finger.
    public static let seek = EdgeCounter(every: 7, once: false)
    /// Changing the track: one a slide, and only for a slide that is meant.
    public static let track = EdgeCounter(every: 18, once: true)
    /// Going along the tabs: far enough apart to stop on the one wanted.
    public static let tabs = EdgeCounter(every: 9, once: false)

    /// How many presses this movement adds, negative for backwards.
    public mutating func move(_ millimetres: Double) -> Int {
        guard !isDone else { return 0 }
        // Turning round starts counting afresh, so the answer comes at once.
        if travelled * millimetres < 0 { travelled = 0 }
        travelled += millimetres
        var count = Int(travelled / every)
        guard count != 0 else { return 0 }
        if once {
            isDone = true
            count = count.signum()
        } else {
            travelled -= Double(count) * every
        }
        return count
    }

    private init(every: Double, once: Bool) {
        self.every = every
        self.once = once
    }
}
