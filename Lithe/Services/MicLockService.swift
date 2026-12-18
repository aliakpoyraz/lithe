import CoreAudio
import Foundation
import LitheUI
import Observation
import os

/// Keeps the input on the Mac's own microphone when Bluetooth headphones connect.
///
/// macOS hands the default input to a headset the moment it connects, and a
/// headset whose microphone is open drops from A2DP to the hands-free profile:
/// the music in your ears turns into a phone line. Putting the input back right
/// after the arrival keeps the headphones sounding like headphones.
///
/// What counts as the system's switch and what counts as a choice is decided by
/// `MicLockPolicy`; this class only feeds it CoreAudio's notifications and does
/// what it says.
@MainActor
@Observable
final class MicLockService {

    static let shared = MicLockService()

    /// The last switch the lock undid, for the settings page to show.
    struct Revert {
        let from: String
        let to: String
        let at: Date
    }

    private(set) var isEnabled: Bool
    /// Empty means "the built-in microphone, whatever it is called on this Mac".
    private(set) var preferredUID: String
    private(set) var lastRevert: Revert?

    private var policy = MicLockPolicy()
    @ObservationIgnored private var knownUIDs: Set<String> = []
    @ObservationIgnored private var isListening = false
    private let defaults = UserDefaults.standard
    private let log = Logger(subsystem: "com.aliakpoyraz.lithe", category: "audio")

    /// A microphone picked by hand this session, which the lock defends instead
    /// of the preferred one while it stays connected.
    var chosenUID: String? { policy.chosen }

    private enum Key {
        static let enabled = "micLockEnabled"
        static let preferred = "micLockPreferredUID"
    }

    /// The mixer's private aggregate devices come and go inside this process and
    /// are not something plugged in.
    private static let ownDevicePrefix = "com.aliakpoyraz.lithe"

    private init() {
        isEnabled = defaults.bool(forKey: Key.enabled)
        preferredUID = defaults.string(forKey: Key.preferred) ?? ""
    }

    // MARK: Settings

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        defaults.set(enabled, forKey: Key.enabled)
    }

    func setPreferredUID(_ uid: String) {
        preferredUID = uid
        defaults.set(uid, forKey: Key.preferred)
    }

    // MARK: State for the views

    /// The microphone the lock falls back to, when it is connected.
    var preferredDevice: AudioService.Device? {
        let inputs = AudioService.shared.inputs
        guard let uid = resolvedPreferredUID(in: inputs) else { return nil }
        return inputs.first { $0.uid == uid }
    }

    /// The microphone the lock is holding the input on right now, or nil when
    /// it is off or has nothing to stand on.
    var guardedDevice: AudioService.Device? {
        guard isEnabled else { return nil }
        let inputs = AudioService.shared.inputs
        let available = Set(inputs.map(\.uid))
        guard let uid = policy.anchor(available: available, preferred: resolvedPreferredUID(in: inputs)) else {
            return nil
        }
        return inputs.first { $0.uid == uid }
    }

    /// Whether this Mac has a built-in microphone for the automatic choice.
    var hasBuiltInMicrophone: Bool {
        AudioService.shared.inputs.contains { AudioService.isBuiltIn($0.id) }
    }

    // MARK: Listening

    /// Installed at launch whether or not the lock is on, so a choice made while
    /// it was off is already known when it is turned on.
    func start() {
        guard !isListening else { return }
        isListening = true
        knownUIDs = Self.currentUIDs()

        let selectors = [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultInputDevice]
        for selector in selectors {
            var address = AudioObjectPropertyAddress(
                mSelector: selector,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectAddPropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject),
                &address,
                DispatchQueue.main
            ) { _, _ in
                MainActor.assumeIsolated {
                    if selector == kAudioHardwarePropertyDevices {
                        MicLockService.shared.devicesChanged()
                    } else {
                        MicLockService.shared.inputChanged()
                    }
                }
            }
        }
    }

    /// Called by `AudioService.select` for every pick made in Lithe.
    func noteUserChoice(_ uid: String) {
        policy.userChose(uid, preferred: resolvedPreferredUID(in: AudioService.devices(direction: .input)))
    }

    private func devicesChanged() {
        let now = Self.uptime
        let current = Self.currentUIDs()
        let added = current.subtracting(knownUIDs)
        let removed = knownUIDs.subtracting(current)
        knownUIDs = current
        guard !added.isEmpty || !removed.isEmpty else { return }

        let inputs = AudioService.devices(direction: .input)
        let target = policy.devicesChanged(
            added: added,
            removed: removed,
            current: Self.defaultInputUID(in: inputs),
            available: Set(inputs.map(\.uid)),
            preferred: resolvedPreferredUID(in: inputs),
            at: now
        )
        schedule(target)
    }

    private func inputChanged() {
        let inputs = AudioService.devices(direction: .input)
        let target = policy.inputChanged(
            to: Self.defaultInputUID(in: inputs),
            available: Set(inputs.map(\.uid)),
            preferred: resolvedPreferredUID(in: inputs),
            at: Self.uptime
        )
        schedule(target)
    }

    // MARK: Switching back

    /// A moment's pause before switching back: the headset is still being set
    /// up when the system hands it the input, and a switch made in the middle
    /// of that is sometimes taken straight back.
    private func schedule(_ target: String?) {
        guard isEnabled, let target else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            self.revert(to: target)
        }
    }

    private func revert(to target: String) {
        guard isEnabled else { return }
        let inputs = AudioService.devices(direction: .input)
        guard let device = inputs.first(where: { $0.uid == target }) else { return }
        let current = inputs.first { $0.id == AudioService.defaultDeviceID(.input) }
        guard current?.uid != target else { return }

        let audio = AudioService.shared
        audio.refresh()
        audio.select(device, direction: .input, userInitiated: false)
        lastRevert = Revert(from: current?.name ?? "—", to: device.name, at: Date())
        log.notice("mic lock: input moved back to \(device.name, privacy: .public)")
    }

    // MARK: Reading

    /// The preferred microphone's UID, or nil when "built-in" was asked for and
    /// this Mac has none.
    private func resolvedPreferredUID(in inputs: [AudioService.Device]) -> String? {
        if !preferredUID.isEmpty { return preferredUID }
        return inputs.first { AudioService.isBuiltIn($0.id) }?.uid
    }

    private static func defaultInputUID(in inputs: [AudioService.Device]) -> String? {
        let id = AudioService.defaultDeviceID(.input)
        return inputs.first { $0.id == id }?.uid
    }

    private static func currentUIDs() -> Set<String> {
        let all = AudioService.devices(direction: .input) + AudioService.devices(direction: .output)
        return Set(all.map(\.uid).filter { !$0.hasPrefix(ownDevicePrefix) })
    }

    /// Monotonic: a clock change must not open or close the window.
    private static var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }
}
