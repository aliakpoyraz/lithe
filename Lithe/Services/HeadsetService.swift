import AppKit
import CoreBluetooth
import Foundation
import IOBluetooth
import LitheUI
import Observation
import os

/// Paired Bluetooth headphones and speakers, one click from connected.
///
/// macOS buries this two menus deep — Control Centre, Bluetooth, the device —
/// and then leaves the sound going to the speakers half the time. Here a click
/// connects the device and moves the output to it, another click lets it go.
///
/// Nothing here touches Bluetooth until the permission is there: the prompt is
/// asked for from a button, never at launch.
@MainActor
@Observable
final class HeadsetService {

    static let shared = HeadsetService()

    struct Headset: Identifiable, Equatable {
        /// The Bluetooth address, normalised; stable across renames.
        let id: String
        let name: String
        let symbol: String
        let isConnected: Bool
        /// 1…100, only for devices that report it.
        let battery: Int?
    }

    enum Access {
        case undecided, allowed, denied
    }

    enum Activity {
        case connecting, disconnecting
    }

    private(set) var access: Access = .undecided
    /// Every paired audio device, sorted by name so the rows do not move about.
    private(set) var headsets: [Headset] = []
    private(set) var activity: [String: Activity] = [:]
    /// Devices whose last connection attempt failed, cleared after a few seconds.
    private(set) var failed: Set<String> = []
    private(set) var hiddenIDs: Set<String>
    private(set) var lastUsedID: String?

    @ObservationIgnored private var devices: [String: IOBluetoothDevice] = [:]
    @ObservationIgnored private var disconnectWatches: [String: IOBluetoothUserNotification] = [:]
    @ObservationIgnored private var connectWatch: IOBluetoothUserNotification?
    @ObservationIgnored private var permissionProbe: CBCentralManager?
    @ObservationIgnored private let bridge = BluetoothBridge()
    private let defaults = UserDefaults.standard
    private let log = Logger(subsystem: "com.aliakpoyraz.lithe", category: "bluetooth")

    private enum Key {
        static let hidden = "headsetsHiddenIDs"
        static let lastUsed = "headsetsLastUsedID"
    }

    private init() {
        hiddenIDs = Set(defaults.stringArray(forKey: Key.hidden) ?? [])
        lastUsedID = defaults.string(forKey: Key.lastUsed)
        access = Self.currentAccess
    }

    /// The ones the panel shows.
    var visibleHeadsets: [Headset] {
        headsets.filter { !hiddenIDs.contains($0.id) }
    }

    func isShown(_ headset: Headset) -> Bool {
        !hiddenIDs.contains(headset.id)
    }

    func setShown(_ shown: Bool, for headset: Headset) {
        if shown { hiddenIDs.remove(headset.id) } else { hiddenIDs.insert(headset.id) }
        defaults.set(Array(hiddenIDs).sorted(), forKey: Key.hidden)
    }

    // MARK: Permission

    /// Starts watching if the permission was already given. Never prompts.
    func activateIfAllowed() {
        access = Self.currentAccess
        if access == .allowed { startListening() }
    }

    /// Asks for the Bluetooth permission. CoreBluetooth rather than IOBluetooth
    /// does the asking: its prompt is asynchronous and reports back, where an
    /// IOBluetooth call made without the permission may simply come back empty.
    func requestAccess() {
        access = Self.currentAccess
        switch access {
        case .allowed:
            startListening()
        case .undecided:
            permissionProbe = CBCentralManager(delegate: bridge, queue: .main)
        case .denied:
            Self.openPrivacySettings()
        }
    }

    static func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth") {
            NSWorkspace.shared.open(url)
        }
    }

    fileprivate func accessChanged() {
        access = Self.currentAccess
        guard access != .undecided else { return }
        permissionProbe = nil
        if access == .allowed { startListening() }
    }

    private static var currentAccess: Access {
        switch CBManager.authorization {
        case .allowedAlways: return .allowed
        case .notDetermined: return .undecided
        default: return .denied
        }
    }

    // MARK: Reading

    private func startListening() {
        if connectWatch == nil {
            // Also reports the devices that are connected already.
            connectWatch = IOBluetoothDevice.register(
                forConnectNotifications: bridge,
                selector: #selector(BluetoothBridge.deviceConnected(_:device:))
            )
        }
        refresh()
    }

    func refresh() {
        guard access == .allowed else {
            headsets = []
            return
        }
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        var found: [String: IOBluetoothDevice] = [:]
        var list: [Headset] = []

        for device in paired where Self.isAudio(device) {
            guard let address = device.addressString else { continue }
            let id = HeadsetMatching.normalizedAddress(address)
            let name = device.nameOrAddress ?? address
            let connected = device.isConnected()
            found[id] = device
            list.append(Headset(
                id: id,
                name: name,
                symbol: HeadsetMatching.symbol(name: name, minorClass: device.deviceClassMinor),
                isConnected: connected,
                battery: connected ? Self.battery(of: device) : nil
            ))
            if connected, disconnectWatches[id] == nil {
                disconnectWatches[id] = device.register(
                    forDisconnectNotification: bridge,
                    selector: #selector(BluetoothBridge.deviceDisconnected(_:device:))
                )
            }
        }

        devices = found
        list.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        if list != headsets { headsets = list }
    }

    /// Headphones, headsets, speakers: the "audio" major device class.
    private static func isAudio(_ device: IOBluetoothDevice) -> Bool {
        Int(device.deviceClassMajor) == Int(kBluetoothDeviceClassMajorAudio)
    }

    /// The battery level the device reports, if it reports one.
    ///
    /// IOBluetooth keeps these out of its headers, so each is asked for only
    /// after checking the device answers to it; on a system without them this
    /// quietly gives nothing rather than raising.
    private static func battery(of device: IOBluetoothDevice) -> Int? {
        func read(_ key: String) -> Int? {
            guard device.responds(to: NSSelectorFromString(key)),
                  let value = device.value(forKey: key) as? NSNumber
            else { return nil }
            let percent = value.intValue
            return (1...100).contains(percent) ? percent : nil
        }
        if let single = read("batteryPercentSingle") { return single }
        if let combined = read("batteryPercentCombined") { return combined }
        // Earbuds report each side; the emptier one is the one that matters.
        return [read("batteryPercentLeft"), read("batteryPercentRight")].compactMap { $0 }.min()
    }

    // MARK: Connecting

    func toggle(_ headset: Headset) {
        headset.isConnected ? disconnect(headset) : connect(headset)
    }

    func connect(_ headset: Headset) {
        guard activity[headset.id] == nil, let device = devices[headset.id] else { return }
        activity[headset.id] = .connecting
        failed.remove(headset.id)

        // Asynchronous: the answer arrives at `connectionComplete` on the bridge.
        let status = device.openConnection(bridge)
        guard status == kIOReturnSuccess else {
            finishConnecting(headset.id, succeeded: false)
            return
        }

        let id = headset.id
        Task { @MainActor in
            // A device that is off or in its case never answers at all.
            try? await Task.sleep(for: .seconds(20))
            if self.activity[id] == .connecting { self.finishConnecting(id, succeeded: false) }
        }
    }

    func disconnect(_ headset: Headset) {
        guard activity[headset.id] == nil, let device = devices[headset.id] else { return }
        activity[headset.id] = .disconnecting
        let id = headset.id

        // `closeConnection` waits for the link to close. A beat first, so the row
        // can say what is happening before the wait.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(50))
            let status = device.closeConnection()
            if status != kIOReturnSuccess {
                self.log.notice("bluetooth: close failed with \(status, privacy: .public)")
            }
            self.activity[id] = nil
            self.refresh()
        }
    }

    fileprivate func connectionCompleted(address: String, status: IOReturn) {
        let id = HeadsetMatching.normalizedAddress(address)
        guard activity[id] == .connecting else { return }
        let connected = status == kIOReturnSuccess || devices[id]?.isConnected() == true
        finishConnecting(id, succeeded: connected)
    }

    private func finishConnecting(_ id: String, succeeded: Bool) {
        activity[id] = nil
        refresh()
        guard succeeded else {
            failed.insert(id)
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(4))
                self.failed.remove(id)
            }
            return
        }
        remember(id)
        if let headset = headsets.first(where: { $0.id == id }) {
            routeOutput(to: headset)
        }
    }

    /// The headset's sound device turns up a moment after the link: CoreAudio
    /// adds it once the audio profile is up. Waited for, then made the output —
    /// macOS often does this itself, but not every time and not for every device.
    private func routeOutput(to headset: Headset) {
        Task { @MainActor in
            for _ in 0..<20 {
                let outputs = AudioService.devices(direction: .output)
                if let output = outputs.first(where: {
                    HeadsetMatching.audioDevice(uid: $0.uid, name: $0.name, belongsTo: headset.id, named: headset.name)
                }) {
                    let audio = AudioService.shared
                    audio.refresh()
                    if audio.currentOutput?.uid != output.uid {
                        audio.select(output, direction: .output)
                    }
                    return
                }
                try? await Task.sleep(for: .milliseconds(500))
            }
            self.log.notice("bluetooth: no sound device turned up for the headset")
        }
    }

    // MARK: Shortcut

    /// Connects or disconnects the headset used last. Returns what to say.
    @discardableResult
    func toggleLast() -> String? {
        activateIfAllowed()
        guard access == .allowed else {
            requestAccess()
            return nil
        }
        refresh()
        let shown = visibleHeadsets
        guard let id = HeadsetMatching.toggleTarget(
            ids: shown.map(\.id),
            connected: Set(shown.filter(\.isConnected).map(\.id)),
            lastUsed: lastUsedID
        ), let headset = shown.first(where: { $0.id == id }) else {
            return L10n.t("headsets.feedback.none")
        }
        toggle(headset)
        return L10n.t(headset.isConnected ? "headsets.feedback.disconnecting" : "headsets.feedback.connecting", headset.name)
    }

    private func remember(_ id: String) {
        lastUsedID = id
        defaults.set(id, forKey: Key.lastUsed)
    }

    // MARK: Notifications

    fileprivate func deviceConnected(address: String) {
        refresh()
        let id = HeadsetMatching.normalizedAddress(address)
        // Headphones that connected on their own count as used too.
        if headsets.contains(where: { $0.id == id && $0.isConnected }) { remember(id) }
    }

    fileprivate func deviceDisconnected(address: String) {
        let id = HeadsetMatching.normalizedAddress(address)
        disconnectWatches.removeValue(forKey: id)?.unregister()
        refresh()
    }
}

/// The Objective-C face IOBluetooth and CoreBluetooth call back into. Hands
/// only the address — a plain string — over to the main actor, never the
/// device object.
private final class BluetoothBridge: NSObject, IOBluetoothDeviceAsyncCallbacks, CBCentralManagerDelegate {

    @objc func deviceConnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        let address = device.addressString ?? ""
        Task { @MainActor in HeadsetService.shared.deviceConnected(address: address) }
    }

    @objc func deviceDisconnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        let address = device.addressString ?? ""
        Task { @MainActor in HeadsetService.shared.deviceDisconnected(address: address) }
    }

    func connectionComplete(_ device: IOBluetoothDevice!, status: IOReturn) {
        let address = device?.addressString ?? ""
        Task { @MainActor in HeadsetService.shared.connectionCompleted(address: address, status: status) }
    }

    func remoteNameRequestComplete(_ device: IOBluetoothDevice!, status: IOReturn) {}
    func sdpQueryComplete(_ device: IOBluetoothDevice!, status: IOReturn) {}

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in HeadsetService.shared.accessChanged() }
    }
}
