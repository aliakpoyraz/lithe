import Foundation
import Observation
import LitheUI

/// What this launch is, worked out before anything else touches the
/// preferences, and what follows from it: the welcome window for someone new,
/// one line in the panel after an update, and once a look at the trackpad's
/// edges.
@MainActor
@Observable
final class Launch {

    static let shared = Launch()

    /// The version whose news has not been seen yet.
    private(set) var unseenNews: String?

    @ObservationIgnored private(set) var kind: LaunchKind = .same
    @ObservationIgnored private let defaults = UserDefaults.standard

    private enum Key {
        static let lastRun = "lastRunVersion"
        static let unseen = "whatsNewUnseen"
        static let welcomed = "welcomeSeen"
        static let toured = "trackpadTourSeen"
    }

    private init() {}

    /// Before `Migration.runOnce()`: that leaves preferences behind, and their
    /// absence is how someone new is recognised.
    func begin() {
        kind = LaunchKind(
            last: defaults.string(forKey: Key.lastRun),
            current: AppVersion.short,
            hasSetup: Migration.hasEarlierSetup
        )
        defaults.set(AppVersion.short, forKey: Key.lastRun)
        if case .updated = kind, WhatsNew.covers(AppVersion.short) {
            defaults.set(AppVersion.short, forKey: Key.unseen)
        }
        // Only news about the version that is running is worth a line.
        let unseen = defaults.string(forKey: Key.unseen)
        unseenNews = unseen == AppVersion.short ? unseen : nil
    }

    var needsWelcome: Bool {
        kind == .first && !defaults.bool(forKey: Key.welcomed)
    }

    func welcomeShown() {
        defaults.set(true, forKey: Key.welcomed)
    }

    /// Once, for whoever updates to the version that brought the edges, or past
    /// it. Not without a trackpad to try them on.
    var needsTrackpadTour: Bool {
        kind.brings("1.3.0") && !defaults.bool(forKey: Key.toured) && TrackpadReader.shared.hasTrackpad
    }

    func trackpadTourShown() {
        defaults.set(true, forKey: Key.toured)
    }

    func newsSeen() {
        unseenNews = nil
        defaults.removeObject(forKey: Key.unseen)
    }
}
