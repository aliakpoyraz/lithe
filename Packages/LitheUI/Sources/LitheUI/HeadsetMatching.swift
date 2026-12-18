import Foundation

/// The small decisions behind the headset list, kept free of IOBluetooth so
/// they can be tested.
public enum HeadsetMatching {

    /// A Bluetooth address reduced to its twelve hex digits, lower case.
    /// IOBluetooth writes `aa-bb-cc-…`, CoreAudio `AA-BB-CC-…:output`, System
    /// Settings `AA:BB:CC:…`.
    public static func normalizedAddress(_ address: String) -> String {
        String(address.lowercased().filter(\.isHexDigit))
    }

    /// Whether a CoreAudio device belongs to the Bluetooth device at `address`.
    ///
    /// Bluetooth audio devices carry the address in their UID; the name is the
    /// fallback for the ones that do not, and it matches because CoreAudio takes
    /// the name from the Bluetooth device.
    public static func audioDevice(uid: String, name: String, belongsTo address: String, named deviceName: String) -> Bool {
        let wanted = normalizedAddress(address)
        if wanted.count == 12, addressPart(of: uid) == wanted { return true }
        return !deviceName.isEmpty && name == deviceName
    }

    /// The address-looking head of a UID such as `AC-1D-DF-12-34-56:output`.
    private static func addressPart(of uid: String) -> String {
        let head = uid.split(separator: ":", maxSplits: 1).first.map(String.init) ?? uid
        return normalizedAddress(head)
    }

    /// Which headset the "connect or disconnect the last headset" shortcut acts on.
    ///
    /// The last one used, if it is still paired and shown; otherwise one that is
    /// connected now, so the shortcut can at least take it off; otherwise the
    /// first in the list.
    public static func toggleTarget(ids: [String], connected: Set<String>, lastUsed: String?) -> String? {
        if let lastUsed, ids.contains(lastUsed) { return lastUsed }
        return ids.first(where: connected.contains) ?? ids.first
    }

    /// An SF Symbol for a paired audio device, from its name and its Bluetooth
    /// minor device class.
    public static func symbol(name: String, minorClass: UInt32) -> String {
        let lowered = name.lowercased()
        if lowered.contains("airpods max") { return "airpodsmax" }
        if lowered.contains("airpods pro") { return "airpodspro" }
        if lowered.contains("airpods") { return "airpods" }
        // Loudspeaker, portable audio, car audio, hi-fi.
        if [0x05, 0x07, 0x08, 0x0A].contains(minorClass) { return "hifispeaker" }
        return "headphones"
    }
}
