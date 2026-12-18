import Foundation

/// Decides when the microphone lock puts the input back, kept free of CoreAudio
/// so it can be tested.
///
/// The problem it solves: when Bluetooth headphones connect, macOS makes their
/// microphone the default input, and a headset whose microphone is in use drops
/// from A2DP to the hands-free profile — music turns into a phone call. Putting
/// the input back on the Mac's own microphone keeps the headphones in A2DP.
///
/// The rule that keeps it from fighting the person at the keyboard: only a
/// switch that follows a device *arriving* is undone. Anything else — a pick in
/// Lithe, in System Settings, in another app — is a choice, and that choice is
/// then defended instead of the preferred microphone for as long as its device
/// stays connected. When it goes, the lock falls back to the preferred one.
///
/// Times are seconds on a monotonic clock (`ProcessInfo.systemUptime`); devices
/// are CoreAudio UIDs.
public struct MicLockPolicy: Sendable {

    /// How long after a device arrives a switch still counts as the system's.
    /// Bluetooth headsets take over the input well within a second; three
    /// leaves room for a slow one without swallowing a deliberate pick.
    public static let window: TimeInterval = 3

    /// The system sometimes takes the input back a second time while a headset
    /// settles. Undoing that is fine; an endless tug of war is not.
    public static let maxRevertsPerArrival = 3

    /// The microphone picked by hand this session, if it is not the preferred one.
    public private(set) var chosen: String?

    private var lastArrival: TimeInterval?
    private var lastDeparture: TimeInterval?
    private var revertsSinceArrival = 0

    /// A switch taken for a choice because no device had arrived yet. CoreAudio
    /// does not promise to report the new device before the switch it causes, so
    /// an arrival shortly after may still turn it into the system's switch.
    private var unattributed: (at: TimeInterval, to: String, chosenBefore: String?)?

    public init() {}

    /// The microphone the lock keeps the input on, or nil when it has nothing to
    /// stand on — no preferred microphone is connected (a Mac mini has no
    /// built-in one), so the lock stays out of the way entirely.
    public func anchor(available: Set<String>, preferred: String?) -> String? {
        guard let preferred, available.contains(preferred) else { return nil }
        if let chosen, available.contains(chosen) { return chosen }
        return preferred
    }

    /// The input was picked by hand inside Lithe. Recorded before the system
    /// reports the switch, so a pick made right after plugging something in is
    /// never mistaken for the system's.
    public mutating func userChose(_ uid: String, preferred: String?) {
        chosen = uid == preferred ? nil : uid
        unattributed = nil
    }

    /// The default input changed. Returns the microphone to switch back to, if any.
    public mutating func inputChanged(
        to uid: String?,
        available: Set<String>,
        preferred: String?,
        at now: TimeInterval
    ) -> String? {
        guard let uid else { return nil }

        // Never undo a move onto the preferred microphone, whoever made it.
        if uid == preferred {
            chosen = nil
            unattributed = nil
            return nil
        }
        // Already where the lock wants it: our own revert, or a repeat.
        if uid == anchor(available: available, preferred: preferred) { return nil }

        if let lastArrival, now - lastArrival <= Self.window {
            return revert(available: available, preferred: preferred, at: now)
        }
        // A device just left and the system fell back to another one. Not a
        // choice to defend and not an arrival to undo.
        if let lastDeparture, now - lastDeparture <= Self.window { return nil }

        unattributed = (now, uid, chosen)
        chosen = uid
        return nil
    }

    /// The device list changed. Returns the microphone to switch back to, if any.
    public mutating func devicesChanged(
        added: Set<String>,
        removed: Set<String>,
        current: String?,
        available: Set<String>,
        preferred: String?,
        at now: TimeInterval
    ) -> String? {
        if !removed.isEmpty {
            lastDeparture = now
            // A choice lasts as long as its device. Headphones picked for one
            // call should not win the input every time they come back.
            if let chosen, removed.contains(chosen) { self.chosen = nil }
        }
        guard !added.isEmpty else { return nil }

        lastArrival = now
        revertsSinceArrival = 0

        guard let pending = unattributed, now - pending.at <= Self.window, current == pending.to else {
            return nil
        }
        // The switch came first and the device that caused it second.
        chosen = pending.chosenBefore
        unattributed = nil
        guard let current, current != preferred,
              current != anchor(available: available, preferred: preferred)
        else { return nil }
        return revert(available: available, preferred: preferred, at: now)
    }

    private mutating func revert(available: Set<String>, preferred: String?, at now: TimeInterval) -> String? {
        guard revertsSinceArrival < Self.maxRevertsPerArrival,
              let target = anchor(available: available, preferred: preferred)
        else { return nil }
        revertsSinceArrival += 1
        // A second grab right after the revert is the same arrival settling.
        lastArrival = now
        return target
    }
}
