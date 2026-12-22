import Foundation

/// How a set of displays was laid out: where each one was and which way round.
public struct Arrangement: Codable, Equatable, Sendable {

    public struct Place: Codable, Equatable, Sendable {
        /// Width, height, pixel width and refresh: enough to tell one mode from
        /// another without the window server's own numbering, which changes.
        public var mode: String
        public var x: Int
        public var y: Int
        /// Degrees clockwise.
        public var rotation: Int

        public init(mode: String, x: Int, y: Int, rotation: Int) {
            self.mode = mode
            self.x = x
            self.y = y
            self.rotation = rotation
        }
    }

    /// By display UUID.
    public var places: [String: Place]

    public init(places: [String: Place]) {
        self.places = places
    }

    /// The displays that are not where they were. Empty when all is well, and
    /// also when this is not the same set of displays: a monitor still waking
    /// up, or one that was unplugged, is not a mix-up.
    public func misplaced(in now: Arrangement) -> Set<String> {
        guard !places.isEmpty, Set(places.keys) == Set(now.places.keys) else { return [] }
        return Set(places.filter { now.places[$0.key] != $0.value }.keys)
    }
}

/// Tells a mix-up after waking or docking from someone rearranging their
/// displays.
///
/// Nothing on the Mac says which of the two it was, so time decides. What
/// changes while the displays are still coming back is suspect and is compared
/// once with what was there before. What changes later was meant, and becomes
/// what to come back to.
public struct ArrangementWatch: Equatable, Sendable {

    public enum Verdict: Equatable, Sendable {
        case nothing
        /// This is how it should be from now on.
        case remember
        /// Put these displays back.
        case restore(Set<String>)
    }

    /// How long after waking or docking a change is suspect.
    public static let window: TimeInterval = 40

    private var suspectUntil: Date?

    public init() {}

    /// The Mac woke, or a display came or went.
    public mutating func disturbed(at now: Date) {
        suspectUntil = now.addingTimeInterval(Self.window)
    }

    /// The change that follows was asked for.
    public mutating func trust() {
        suspectUntil = nil
    }

    /// Called when the displays have been still for a moment.
    ///
    /// - Parameter remembered: how this same set of displays was last left.
    public mutating func settled(_ current: Arrangement, remembered: Arrangement?, at now: Date) -> Verdict {
        guard !current.places.isEmpty else { return .nothing }
        guard let remembered else { return .remember }
        guard let until = suspectUntil, now < until else { return current == remembered ? .nothing : .remember }
        // One look per disturbance, whatever it finds: if putting it back does
        // not take, trying again and again would be worse than the mix-up.
        suspectUntil = nil
        let wrong = remembered.misplaced(in: current)
        return wrong.isEmpty ? .nothing : .restore(wrong)
    }
}
