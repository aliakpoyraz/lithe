import AppKit
import ApplicationServices
import Foundation
import LitheUI
import Observation

/// What macOS lets Lithe do to other apps' windows and to input events.
enum AccessibilityGrant: Equatable, Sendable {
    /// Everything Lithe needs.
    case full
    /// Allowed for a few chosen apps only, an answer macOS 27.3 added. The old
    /// check calls this a yes, but an event tap needs the whole Mac, so it has
    /// to be told apart or the features stop without a word.
    case partial
    case none

    /// Asks macOS now. Safe from any thread.
    static func current() -> AccessibilityGrant {
        guard AXIsProcessTrusted() else { return .none }
        guard #available(macOS 27.3, *), let question = everyApp else { return .full }
        return AXIsProcessTrustedWithOptions(question as CFDictionary) ? .full : .partial
    }

    /// The options that ask about every app at once. Looked up rather than
    /// linked: the SDK Lithe is built with may be older than the system it runs
    /// on. Without them the plain answer stands.
    private static var everyApp: [String: String]? {
        guard let key = constant("kAXTrustedCheckOptionTargetBundleIdentifier"),
              let all = constant("kAXTrustedCheckTargetAllApplications")
        else { return nil }
        return [key: all]
    }

    private static func constant(_ name: String) -> String? {
        // RTLD_DEFAULT: ApplicationServices is already loaded.
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil }
        return symbol.assumingMemoryBound(to: Optional<Unmanaged<CFString>>.self)
            .pointee?.takeUnretainedValue() as String?
    }
}

/// The permission behind smooth scrolling, the mouse buttons, the monitor keys,
/// window placement and the Dock position, in one place.
///
/// It is also the guard. macOS says nothing when the permission is granted or
/// taken back, so while any feature depends on it this looks once a second. A
/// permission that goes away while an event tap is live can hold up the input
/// of the whole Mac, so the taps come down the moment it does; when it comes
/// back they return by themselves.
@MainActor
@Observable
final class AccessibilityAccess {

    static let shared = AccessibilityAccess()

    /// A feature that runs an event tap.
    struct Client {
        /// Whether the feature is switched on, and so wants the permission.
        let isWanted: @MainActor () -> Bool
        /// The permission arrived (true) or went away (false).
        let changed: @MainActor (Bool) -> Void
    }

    private(set) var grant = AccessibilityGrant.current()

    var isGranted: Bool { grant == .full }

    @ObservationIgnored private var clients: [String: Client] = [:]
    @ObservationIgnored private var watch: Timer?
    @ObservationIgnored private var hasPrompted = false

    private init() {
        // Posted when the list in System Settings changes. Undocumented, so it
        // only makes the answer arrive sooner; the timer is what is relied on.
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main
        ) { _ in
            _ = MainActor.assumeIsolated { AccessibilityAccess.shared.refresh() }
            // The answer can lag a moment behind the notice.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                _ = MainActor.assumeIsolated { AccessibilityAccess.shared.refresh() }
            }
        }
    }

    // MARK: Features

    func register(_ name: String, _ client: Client) {
        clients[name] = client
        updateWatch()
    }

    /// A feature was switched on or off.
    func wantsChanged() {
        refresh()
        updateWatch()
    }

    // MARK: The answer

    @discardableResult
    func refresh() -> Bool {
        let now = AccessibilityGrant.current()
        guard now != grant else { return isGranted }
        let had = isGranted
        grant = now
        Log.scroll.notice("accessibility permission is now \(String(describing: now), privacy: .public)")
        if had != isGranted {
            for client in clients.values { client.changed(isGranted) }
        }
        return isGranted
    }

    /// The button that asks. The first press shows macOS's own question, which
    /// also puts Lithe on the list; macOS shows that only once, so every later
    /// press opens the page itself instead of doing nothing.
    ///
    /// The permission belongs to the signature: a self-built Lithe has to be
    /// approved again after every rebuild.
    func request() {
        guard !refresh() else { return }
        if hasPrompted || grant == .partial {
            openSettings()
        } else {
            hasPrompted = true
            // The constant itself is a mutable global as far as Swift 6 is
            // concerned; its value has been this string since it was introduced.
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        }
        updateWatch()
    }

    func openSettings() {
        NSWorkspace.shared.open(AccessPane.settingsURL)
    }

    // MARK: The guard

    private func updateWatch() {
        let needed = clients.values.contains { $0.isWanted() }
        if needed, watch == nil {
            let timer = Timer(timeInterval: 1, repeats: true) { _ in
                MainActor.assumeIsolated { AccessibilityAccess.shared.tick() }
            }
            timer.tolerance = 0.2
            // Common modes: an open menu must not stop the guard.
            RunLoop.main.add(timer, forMode: .common)
            watch = timer
        } else if !needed {
            watch?.invalidate()
            watch = nil
        }
    }

    private func tick() {
        refresh()
        updateWatch()
    }
}
