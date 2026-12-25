import Foundation

/// Lithe's whole setup in one file: preferences, scenes and the network rules,
/// to carry to another Mac or to keep before trying something.
///
/// A property list, so it can be opened and read. A file from anywhere can be
/// handed to Lithe, so only settings named here are ever taken out of one, and
/// the two attachments are checked by the code that owns them before anything
/// is written.
public struct SettingsArchive {

    public enum Failure: Error, Equatable {
        /// Not a file Lithe wrote.
        case unreadable
        /// Written by a later Lithe, in a form this one does not know.
        case newer
    }

    public static let format = 1
    public static let fileExtension = "lithesettings"
    /// Far above any real setup; a larger file is not one of ours.
    static let sizeLimit = 5_000_000

    public var appVersion: String
    public private(set) var preferences: [String: Any]
    /// `profiles.json` as it is on disk.
    public var profiles: Data?
    /// The network half's own config file.
    public var network: Data?

    public init(appVersion: String, preferences: [String: Any], profiles: Data?, network: Data?) {
        self.appVersion = appVersion
        self.preferences = preferences.filter { Self.travels($0.key) }
        self.profiles = profiles
        self.network = network
    }

    // MARK: What travels

    private static let keys: Set<String> = [
        "language", "autoApplyProfiles", "persistModeChanges", "showHiddenModes", "showLowResolutionTwins",
        "smoothScrollEnabled", "mouseReverseVertical", "mouseReverseHorizontal", "mouseButtonMap",
        "dockMode", "dockLastMode", "panelLayout", "hotkeyBindings",
        "caffeineKeepsDisplayAwake", "caffeineWatchedApps", "caffeineKeepsAwakeWithLidClosed", "lidAwakeThreshold",
        "presentationBlacksOutOtherScreens",
        "audioVolumeByUID", "appAudioMixerLevels", "appAudioMixerDevices",
    ]
    private static let prefixes = ["brightness.", "micLock", "hud.", "monitor.", "schedule.", "arrangement.", "trackpad."]

    /// Settings travel; notes about this Mac or this copy — window positions,
    /// Sparkle's own, a virtual display being restored — stay behind.
    public static func travels(_ key: String) -> Bool {
        keys.contains(key) || prefixes.contains { key.hasPrefix($0) }
    }

    // MARK: The file

    private enum Field {
        static let format = "LitheSettings"
        static let version = "version"
        static let preferences = "preferences"
        static let profiles = "profiles"
        static let network = "network"
    }

    public func encoded() throws -> Data {
        var root: [String: Any] = [
            Field.format: Self.format,
            Field.version: appVersion,
            Field.preferences: preferences,
        ]
        root[Field.profiles] = profiles
        root[Field.network] = network
        return try PropertyListSerialization.data(fromPropertyList: root, format: .xml, options: 0)
    }

    public init(data: Data) throws {
        guard data.count <= Self.sizeLimit,
              let root = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let format = root[Field.format] as? Int
        else { throw Failure.unreadable }
        guard format <= Self.format else { throw Failure.newer }
        // Without them an import would clear every setting and put none back.
        guard let preferences = root[Field.preferences] as? [String: Any] else { throw Failure.unreadable }
        self.init(
            appVersion: root[Field.version] as? String ?? "?",
            preferences: preferences,
            profiles: root[Field.profiles] as? Data,
            network: root[Field.network] as? Data
        )
    }
}
