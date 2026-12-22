import Foundation
import LitheUI
import NetworkKit

/// Brings an existing setup along from earlier builds, once.
///
/// Preferences are keyed by bundle identifier and files live in a folder named
/// after the app, so without this someone updating would open a factory-fresh
/// app: language back to system, profiles and DPI rules gone. Earlier builds
/// used other identifiers and folder names; they are listed here and nowhere
/// else.
///
/// Copies, never moves: the earlier preferences and folders stay exactly as
/// they were, and nothing this app has already written is replaced
/// (`CarryOver` holds those rules and their tests). Runs before any service
/// reads a preference or a file.
enum Migration {

    private static let doneKey = "carriedOverEarlierBuilds"

    /// Earlier builds' preference domains, newest first. The oldest only ever
    /// held these few settings worth keeping.
    private static let domains: [(name: String, keys: Set<String>?)] = [
        ("com.aliakpoyraz.kalfa", nil),
        ("com.aliakpoyraz.klapa", [
            "language",
            "autoApplyProfiles",
            "persistModeChanges",
            "showHiddenModes",
            "showLowResolutionTwins",
            "smoothScrollEnabled",
        ]),
    ]

    /// Bookkeeping an earlier build kept for its own carry-over.
    private static let markers: Set<String> = ["migratedFromKlapa"]

    /// Earlier builds' folders in Application Support, and where their files
    /// go now. Nil means this app's own folder.
    private static let folders: [(old: String, new: URL?)] = [
        // Profiles and the built-in display record.
        ("Klapa", nil),
        // The lid-awake record.
        ("Kalfa", nil),
        // DPI rules and the proxy recovery file.
        ("ezDPI", Bypass.dataFolder),
    ]

    /// Whether Lithe, under this name or an earlier one, has run here before.
    /// Meant to be read before `runOnce`.
    static var hasEarlierSetup: Bool {
        let defaults = UserDefaults.standard
        return defaults.bool(forKey: doneKey)
            || domains.contains { defaults.persistentDomain(forName: $0.name) != nil }
    }

    static func runOnce(defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: doneKey) else { return }
        carryPreferences(into: defaults)
        carryFiles()
        // Set even when a file failed: a second attempt could bring back a
        // record this app has since cleared, which is worse than a missing one.
        defaults.set(true, forKey: doneKey)
    }

    private static func carryPreferences(into defaults: UserDefaults) {
        let own = Bundle.main.bundleIdentifier.flatMap { defaults.persistentDomain(forName: $0) } ?? [:]
        let sources = domains.compactMap { domain in
            defaults.persistentDomain(forName: domain.name).map {
                CarryOver.PreferenceSource(values: $0, keys: domain.keys)
            }
        }
        guard !sources.isEmpty else { return }
        let values = CarryOver.preferences(from: sources, existing: Set(own.keys), excluded: markers)
        for (key, value) in values {
            defaults.set(value, forKey: key)
        }
        Log.display.notice("carried over \(values.count, privacy: .public) preferences from earlier builds")
    }

    private static func carryFiles() {
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first ?? URL(fileURLWithPath: NSHomeDirectory())
        let own = base.appendingPathComponent("Lithe", isDirectory: true)
        for folder in folders {
            let report = CarryOver.copyFiles(
                from: base.appendingPathComponent(folder.old, isDirectory: true),
                to: folder.new ?? own
            )
            if !report.copied.isEmpty || !report.failed.isEmpty {
                Log.display.notice("carried over \(report.copied.count, privacy: .public) files, \(report.failed.count, privacy: .public) failed: \(report.failed.joined(separator: ", "), privacy: .public)")
            }
        }
    }
}
