import Foundation

/// What this launch is to the person at the Mac: their first, the first after
/// an update, or an ordinary one. Decides between the welcome window, the line
/// about what is new, and saying nothing.
public enum LaunchKind: Equatable, Sendable {
    case first
    /// The version that ran before, or nil when it was one from before Lithe
    /// kept a note of it.
    case updated(from: String?)
    case same

    /// - Parameters:
    ///   - last: the version noted by the previous launch.
    ///   - current: the version running now.
    ///   - hasSetup: whether earlier use left preferences behind. Versions up
    ///     to 1.0.1 kept no note, so this is what tells their users from
    ///     someone new.
    public init(last: String?, current: String, hasSetup: Bool) {
        guard let last else {
            self = hasSetup ? .updated(from: nil) : .first
            return
        }
        self = Self.isNewer(current, than: last) ? .updated(from: last) : .same
    }

    /// Whether this is the update that brought `version`, however many were
    /// skipped on the way.
    public func brings(_ version: String) -> Bool {
        guard case .updated(let last) = self else { return false }
        return last.map { Self.isNewer(version, than: $0) } ?? true
    }

    /// Compares number by number: "1.10" is newer than "1.9". Going back to an
    /// older copy is not an update.
    static func isNewer(_ a: String, than b: String) -> Bool {
        a.compare(b, options: .numeric) == .orderedDescending
    }
}
