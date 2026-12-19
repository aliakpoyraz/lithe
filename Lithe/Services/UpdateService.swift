import AppKit
import Observation
import Security
import Sparkle

/// New versions, through Sparkle.
///
/// Once a day Sparkle reads the appcast every release uploads next to its zip,
/// and when there is something newer it checks the download's EdDSA signature
/// and Developer ID before installing it. Nothing about this Mac is sent: the
/// request is a plain download of one public file.
///
/// Lithe lives in the menu bar, so an update found on the schedule is not
/// thrown in front of whatever the person is doing. Sparkle's "gentle
/// reminders" hand it to us instead, and the panel shows a line saying a new
/// version is ready; Sparkle only takes the stage on its own right after launch,
/// when nothing else is going on yet. A check asked for by hand always shows
/// Sparkle's window at once.
@MainActor
@Observable
final class UpdateService: NSObject {

    static let shared = UpdateService()

    /// A version found on the schedule and waiting for the person to look.
    private(set) var pendingVersion: String?

    /// Whether this copy updates itself at all. A build without a team
    /// identifier — a fresh clone built ad-hoc — never does: replacing someone's
    /// work-in-progress with the release would be a nasty surprise.
    let isEnabled: Bool

    @ObservationIgnored private var controller: SPUStandardUpdaterController?

    private override init() {
        isEnabled = Self.teamIdentifier() != nil
        super.init()
        if isEnabled {
            controller = SPUStandardUpdaterController(
                startingUpdater: false,
                updaterDelegate: nil,
                userDriverDelegate: self
            )
        }
    }

    func start() {
        controller?.startUpdater()
    }

    /// Settings' switch. Sparkle keeps the value in Lithe's defaults.
    var automaticallyChecks: Bool {
        get {
            access(keyPath: \.automaticallyChecks)
            return controller?.updater.automaticallyChecksForUpdates ?? false
        }
        set {
            withMutation(keyPath: \.automaticallyChecks) {
                controller?.updater.automaticallyChecksForUpdates = newValue
            }
        }
    }

    var lastCheck: Date? {
        controller?.updater.lastUpdateCheckDate
    }

    /// Shows Sparkle's window: either the update the panel mentioned, brought
    /// into focus, or a fresh check.
    func checkNow() {
        guard let controller else { return }
        NSApp.activate()
        controller.checkForUpdates(nil)
    }

    private static func teamIdentifier() -> String? {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(
            staticCode,
            SecCSFlags(rawValue: kSecCSSigningInformation),
            &info
        ) == errSecSuccess else { return nil }
        return (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String
    }
}

extension UpdateService: @preconcurrency SPUStandardUserDriverDelegate {

    var supportsGentleScheduledUpdateReminders: Bool { true }

    /// Sparkle shows the update itself only when it would not interrupt: just
    /// after launch. Any other time the panel mentions it instead.
    func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem,
        andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        immediateFocus
    }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool,
        forUpdate update: SUAppcastItem,
        state: SPUUserUpdateState
    ) {
        if !handleShowingUpdate {
            pendingVersion = update.displayVersionString
        }
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        pendingVersion = nil
    }

    func standardUserDriverWillFinishUpdateSession() {
        pendingVersion = nil
    }
}
