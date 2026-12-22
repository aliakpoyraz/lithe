import CoreGraphics
import Foundation

/// A saved setup — a scene — remembered per *arrangement*.
///
/// The `setKey` is the point of the whole thing: macOS keeps a separate saved
/// configuration for every combination of connected panels, so the setup you
/// carefully chose with the lid open is a different record from the one used when
/// the lid is shut. A profile captures one such combination and can be re-applied
/// whenever that same combination appears.
struct Profile: Codable, Identifiable, Hashable {

    struct Entry: Codable, Hashable {
        /// Stable panel UUID; survives unplugging.
        let displayUUID: String
        /// Remembered for the UI, so a profile is readable when the panel is absent.
        let displayName: String
        /// Resolution + refresh, matched by value rather than by IODisplayModeID.
        let mode: ScreenMode.Fingerprint
        /// DDC brightness 0-100, when it was readable at save time.
        var brightness: Int?
        /// DDC contrast 0-100, when it was readable at save time.
        var contrast: Int?
        /// Brightness on Lithe's own scale, which also covers the built-in
        /// display and the darkening below zero. Absent in scenes saved before
        /// 1.2, which carry only `brightness`.
        var level: Double?
        /// Place on the desktop and which way round, absent in profiles saved
        /// before 1.2: those leave both as they are. The display at 0, 0 is the
        /// main one.
        var x: Int?
        var y: Int?
        var rotation: Int?
        /// The monitor's input, when it was asked to ride along.
        var input: Int?
    }

    let id: UUID
    var name: String
    var setKey: DisplaySetKey
    var entries: [Entry]
    /// Re-apply automatically the next time this exact set of panels appears.
    var autoApply: Bool
    /// Also push the saved DDC values when applying.
    var restoresBrightness: Bool
    /// Scene extras. Each is nil when the scene does not touch that part of the
    /// machine, which is why they are optional rather than defaulted: a scene
    /// that says nothing about sound must not silently move the sound.
    var audioOutputUID: String?
    /// Kept only so the scene reads properly when the device is unplugged.
    var audioOutputName: String?
    /// `Bypass.Mode` raw value: auto, on or off.
    var dpiMode: String?
    var caffeine: Bool?
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        setKey: DisplaySetKey,
        entries: [Entry],
        autoApply: Bool = true,
        restoresBrightness: Bool = false,
        audioOutputUID: String? = nil,
        audioOutputName: String? = nil,
        dpiMode: String? = nil,
        caffeine: Bool? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.setKey = setKey
        self.entries = entries
        self.autoApply = autoApply
        self.restoresBrightness = restoresBrightness
        self.audioOutputUID = audioOutputUID
        self.audioOutputName = audioOutputName
        self.dpiMode = dpiMode
        self.caffeine = caffeine
        self.createdAt = createdAt
    }

    /// Whether this scene reaches past the displays.
    var hasExtras: Bool {
        audioOutputUID != nil || dpiMode != nil || caffeine != nil
    }

    /// Human hint about what this arrangement is, used for default naming.
    var displayCountLabel: String {
        entries.count == 1 ? "Tek ekran" : "\(entries.count) ekran"
    }
}

extension Profile.Entry {

    /// Profiles can arrive in a settings file somebody else wrote. A mode no
    /// display has is refused; anything else out of range counts as not saved.
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        func number(_ key: CodingKeys, _ range: ClosedRange<Int>) throws -> Int? {
            try box.decodeIfPresent(Int.self, forKey: key).flatMap { range.contains($0) ? $0 : nil }
        }
        let mode = try box.decode(ScreenMode.Fingerprint.self, forKey: .mode)
        let sizes = [mode.width, mode.height, mode.pixelWidth, mode.pixelHeight, mode.refreshRate]
        guard sizes.allSatisfy((0...100_000).contains) else {
            throw DecodingError.dataCorruptedError(forKey: .mode, in: box, debugDescription: "not a display mode")
        }
        self.init(
            displayUUID: try box.decode(String.self, forKey: .displayUUID),
            displayName: try box.decode(String.self, forKey: .displayName),
            mode: mode,
            brightness: try number(.brightness, 0...100),
            contrast: try number(.contrast, 0...100),
            level: try box.decodeIfPresent(Double.self, forKey: .level),
            x: try number(.x, -1_000_000...1_000_000),
            y: try number(.y, -1_000_000...1_000_000),
            rotation: try number(.rotation, 0...270),
            input: try number(.input, 0...0xFF)
        )
    }
}
