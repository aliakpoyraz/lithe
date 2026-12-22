import AppKit
import NetworkKit
import UniformTypeIdentifiers
import LitheUI

/// Writes Lithe's setup to one file and reads it back.
///
/// Reading one in replaces the setup that is there, so the current one is
/// written next to the profiles first, and Lithe starts again afterwards: its
/// services read their preferences once, at launch.
@MainActor
enum SettingsTransfer {

    /// What was picked, checked and ready to be put in place.
    struct Incoming {
        let archive: SettingsArchive
        let profiles: [Profile]?
        let fileName: String
    }

    enum Failure: Error {
        case unreadable, newer, notWritten

        var message: String {
            switch self {
            case .unreadable: return L10n.t("transfer.error.unreadable")
            case .newer: return L10n.t("transfer.error.newer")
            case .notWritten: return L10n.t("transfer.error.notWritten")
            }
        }
    }

    private static var fileType: UTType {
        UTType(filenameExtension: SettingsArchive.fileExtension) ?? .propertyList
    }

    // MARK: Out

    /// True once written, nil when the person changed their mind.
    static func export() throws(Failure) -> Bool? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [fileType]
        let day = Date().formatted(.iso8601.year().month().day())
        panel.nameFieldStringValue = "Lithe \(day).\(SettingsArchive.fileExtension)"
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        try write(to: url)
        return true
    }

    private static func write(to url: URL) throws(Failure) {
        let id = Bundle.main.bundleIdentifier ?? "com.aliakpoyraz.lithe"
        let archive = SettingsArchive(
            appVersion: AppVersion.short,
            preferences: UserDefaults.standard.persistentDomain(forName: id) ?? [:],
            profiles: DisplayCenter.shared.profiles.exported(),
            network: Bypass.exportedConfig()
        )
        do {
            try archive.encoded().write(to: url, options: .atomic)
        } catch {
            Log.profile.error("settings not written: \(error.localizedDescription, privacy: .public)")
            throw .notWritten
        }
    }

    // MARK: In

    static func choose() throws(Failure) -> Incoming? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [fileType]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        guard let data = try? Data(contentsOf: url) else { throw .unreadable }

        let archive: SettingsArchive
        do {
            archive = try SettingsArchive(data: data)
        } catch {
            throw (error as? SettingsArchive.Failure) == .newer ? .newer : .unreadable
        }
        // Both attachments are read in full before anything is replaced: a file
        // that is half right changes nothing.
        var profiles: [Profile]?
        if let data = archive.profiles {
            guard let decoded = ProfileStore.decode(data) else { throw .unreadable }
            profiles = decoded
        }
        if let data = archive.network, !Bypass.canImport(data) { throw .unreadable }
        return Incoming(archive: archive, profiles: profiles, fileName: url.lastPathComponent)
    }

    /// Puts it in place and starts Lithe again.
    static func apply(_ incoming: Incoming) throws(Failure) {
        try write(to: backupURL)

        let defaults = UserDefaults.standard
        let id = Bundle.main.bundleIdentifier ?? "com.aliakpoyraz.lithe"
        for key in (defaults.persistentDomain(forName: id) ?? [:]).keys where SettingsArchive.travels(key) {
            defaults.removeObject(forKey: key)
        }
        for (key, value) in incoming.archive.preferences {
            defaults.set(value, forKey: key)
        }
        if let profiles = incoming.profiles { DisplayCenter.shared.profiles.replaceAll(with: profiles) }
        if let network = incoming.archive.network { Bypass.importConfig(network) }
        relaunch()
    }

    /// The setup an import replaced, for the way back.
    static var backupURL: URL {
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first ?? URL(fileURLWithPath: NSHomeDirectory())
        return base
            .appendingPathComponent("Lithe", isDirectory: true)
            .appendingPathComponent("before-import.\(SettingsArchive.fileExtension)")
    }

    /// Quits the ordinary way, so everything Lithe holds is put back, and opens
    /// again once this process is gone.
    private static func relaunch() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c",
            "i=0; while /bin/kill -0 \"$1\" 2>/dev/null && [ $i -lt 100 ]; do /bin/sleep 0.1; i=$((i+1)); done; /usr/bin/open \"$2\"",
            "sh", String(getpid()), Bundle.main.bundlePath,
        ]
        do {
            try process.run()
        } catch {
            Log.profile.error("relaunch helper failed: \(error.localizedDescription, privacy: .public)")
            return
        }
        NSApp.terminate(nil)
    }
}
