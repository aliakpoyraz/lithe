import Foundation

/// Where something that is playing was at one moment, and so where it is now.
public struct PlaybackPosition: Equatable, Sendable {

    public let elapsed: Double
    public let duration: Double
    /// 1 while it plays, 0 while it is paused.
    public let rate: Double
    public let at: Date

    /// Nothing for a live stream or a player that gives no length: there is no
    /// place in it to go to.
    public init?(elapsed: Double, duration: Double, rate: Double, at: Date) {
        guard elapsed.isFinite, duration.isFinite, rate.isFinite, duration > 1, elapsed >= 0 else { return nil }
        self.elapsed = elapsed
        self.duration = duration
        self.rate = rate
        self.at = at
    }

    /// The second to go to for a skip of that many seconds. Stops short of the
    /// end, which in most players would start the next one.
    public func target(skipping seconds: Double, now: Date) -> Double {
        let current = min(elapsed + max(now.timeIntervalSince(at), 0) * rate, duration)
        return min(max(current + seconds, 0), max(duration - 1, 0))
    }

    /// "4:05", or "1:04:05" from an hour on.
    public static func clock(_ seconds: Double) -> String {
        let whole = Int(max(seconds, 0))
        let (hours, minutes, rest) = (whole / 3600, whole / 60 % 60, whole % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, rest)
            : String(format: "%d:%02d", minutes, rest)
    }
}
